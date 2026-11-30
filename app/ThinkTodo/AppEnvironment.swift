import Foundation
import Observation
import ThinkTodoCore
import ThinkTodoPersistence

/// Foundation(ObjectiveC)의 `Category`와 이름이 겹친다. 앱 코드는 이 별칭만 쓴다.
typealias TodoCategory = ThinkTodoCore.Category

/// 앱이 쓰는 저장소, 서비스, 서버 연결을 한 번 조립해 들고 있는다.
///
/// `store`와 `service`는 앱 프로세스 안에서 하나다. iOS에서는 위젯 확장이 같은 파일을 자기 프로세스에서 따로
/// `SwiftDataStore`로 열어 쓴다(그 쓰기가 앱의 다음 읽기에 보이는지는 한 프로세스 안 두 인스턴스로만 확인했다).
/// 서버 주소나 키가 바뀌면 `sync`만 새로 만든다. 그래서 `SyncEngine`을 붙잡고 있는 쪽(A4의
/// `SyncScheduler`)은 인스턴스를 저장하지 말고 쓸 때마다 `sync`를 읽어야 한다.
///
/// 키는 키체인에서 비동기로 읽는다(`init`은 동기). 읽기가 끝나기 전에는 `sync`가 없으므로, 키가 필요한 쪽은 먼저
/// `ready()`를 기다린다.
@MainActor @Observable
final class AppEnvironment {
  /// 어떤 저장소와 키 보관소로 조립할지.
  enum Mode: Equatable {
    /// 실제 앱: 파일 저장소, 키체인.
    case persistent
    /// `-ThinkTodoInMemory` 실행 인자 또는 `THINKTODO_IN_MEMORY=1`: 할 일과 키를 메모리에만 둔다(UI 확인용).
    /// 서버 주소 설정은 그대로 읽고 쓴다.
    case inMemory
    /// 단위 테스트: 메모리 저장소, 메모리 키 보관소, 서버 주소 없음, 네트워크 전송 불가.
    case test

    static func detected(
      environment: [String: String] = ProcessInfo.processInfo.environment,
      arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Mode {
      if environment["XCTestConfigurationFilePath"] != nil { return .test }
      if arguments.contains("-ThinkTodoInMemory") || environment["THINKTODO_IN_MEMORY"] == "1" {
        return .inMemory
      }
      return .persistent
    }
  }

  static let serverURLKey = "serverURL"

  let mode: Mode
  /// 저장소 파일 경로. 메모리 저장소면 nil.
  let storeURL: URL?
  let store: SwiftDataStore
  let service: TodoService
  /// 아침 알림이 쓰는 알림 센터. 테스트 모드와 XCTest 아래에서는 가짜라서 권한 창도 실제 예약도 일어나지 않는다.
  let notificationCenter: any NotificationCenterClient
  let notifications: MorningNotificationModel

  /// 서버 원점(`http://host:port`). 경로를 갖지 않는다(`/api/v1`은 코어가 붙인다). 없으면 nil.
  private(set) var serverURL: URL?
  /// 저장된 키가 있다. 키 값은 화면에 올리지 않고 있는지만 알린다.
  private(set) var hasAPIKey = false
  /// 서버 주소와 키가 모두 있을 때만 있다. 없으면 앱은 서버 없이도 로컬로 완전히 동작한다.
  private(set) var sync: SyncEngine?

  @ObservationIgnored private var apiKey: String?
  private let defaults: UserDefaults
  private let keyStore: any APIKeyStore
  private let transport: any HTTPTransport
  /// 키체인에서 키를 읽는 작업. `ready()`가 기다린다.
  @ObservationIgnored private var keyLoad: Task<Void, Never>?
  /// 연결(주소·키)을 바꾸는 일은 한 번에 하나만 돈다. 두 변경이 겹치면 한쪽이 만든 엔진을 다른 쪽이 되돌리지 못한 채 덮는다.
  @ObservationIgnored private var changeInProgress = false
  @ObservationIgnored private var changeWaiters: [CheckedContinuation<Void, Never>] = []

  /// 저장소를 열 수 없으면 던진다(앱은 오류 화면을 보인다).
  /// `transport`와 `keyStore`는 테스트가 응답과 키 저장을 정해 끼우는 자리다. 비우면 모드가 정한 것을 쓴다.
  init(
    mode: Mode = .detected(), defaults: UserDefaults? = nil,
    transport: (any HTTPTransport)? = nil, keyStore: (any APIKeyStore)? = nil
  ) throws {
    self.mode = mode
    switch mode {
    case .persistent:
      storeURL = SharedStoreLocation.url
      self.keyStore = keyStore ?? KeychainAPIKeyStore()
      self.transport = transport ?? URLSessionTransport()
      self.defaults = defaults ?? SharedStoreLocation.userDefaults
    case .inMemory:
      storeURL = nil
      self.keyStore = keyStore ?? InMemoryAPIKeyStore()
      self.transport = transport ?? URLSessionTransport()
      self.defaults = defaults ?? SharedStoreLocation.userDefaults
    case .test:
      storeURL = nil
      self.keyStore = keyStore ?? InMemoryAPIKeyStore()
      self.transport = transport ?? UnreachableTransport()
      self.defaults = defaults ?? UserDefaults(suiteName: "ThinkTodoTests-\(UUID().uuidString)") ?? .standard
    }
    store = try SwiftDataStore(url: storeURL)
    service = TodoService(store: store)
    let center = Self.makeNotificationCenter(for: mode)
    notificationCenter = center
    notifications = MorningNotificationModel(store: store, center: center, defaults: self.defaults)

    if mode != .test,
      let saved = self.defaults.string(forKey: Self.serverURLKey),
      let url = URL(string: saved)
    {
      serverURL = Self.origin(of: url)
    }
    keyLoad = Task { await self.loadSavedKey() }
  }

  /// 저장된 키를 읽는 일이 끝날 때까지 기다린다. 끝난 뒤에는 바로 돌아온다.
  /// 이 뒤에야 `sync`와 `hasAPIKey`가 저장된 키를 따른다.
  func ready() async {
    await keyLoad?.value
  }

  /// 서버 주소를 바꾼다. `nil`은 서버 연결을 끊는다. 같은 주소면 아무것도 하지 않는다.
  /// 쓸 수 없는 주소(http·https가 아니거나 호스트가 없음)는 아무것도 바꾸지 않고 `false`를 돌려준다.
  /// 주소가 실제로 바뀌면 받은 위치(`lastPulledSeq`)를 처음으로 되돌린다(다른 서버의 번호는 뜻이 없다). 키는 그대로 둔다.
  @discardableResult
  func setServerURL(_ url: URL?) async -> Bool {
    let origin: URL?
    if let url {
      guard let normalized = Self.origin(of: url) else { return false }
      origin = normalized
    } else {
      origin = nil
    }
    await ready()
    await beginChange()
    defer { endChange() }
    guard origin != serverURL else { return true }

    await changeConnection {
      if let origin {
        defaults.set(origin.absoluteString, forKey: Self.serverURLKey)
      } else {
        defaults.removeObject(forKey: Self.serverURLKey)
      }
      serverURL = origin
    }
    return true
  }

  /// 키를 바꾼다. 앞뒤 공백은 떼고, `nil`이나 빈 문자열은 키를 지운다. 같은 키면 아무것도 하지 않는다.
  /// 키가 실제로 바뀌면(넣기, 바꾸기, 지우기) 받은 위치를 처음으로 되돌린다. 바뀌었으면 `true`.
  /// 키는 키체인에만 두고 `UserDefaults`나 로그, 메시지에는 두지 않는다.
  @discardableResult
  func setAPIKey(_ text: String?) async -> Bool {
    let key = Self.normalizedKey(text)
    await ready()
    await beginChange()
    defer { endChange() }
    guard key != apiKey else { return false }

    await changeConnection {
      await keyStore.save(key)
      apiKey = key
      hasAPIKey = key != nil
    }
    return true
  }

  /// 저장된 서버 주소와 키로 서버에 닿는지, 키가 맞는지 확인한다. 서버 주소가 없으면 nil.
  /// 요청은 서버 데이터를 바꾸지 않는다. 결과는 호출하는 쪽이 쓰기 전에 그 사이 연결이 바뀌지 않았는지 본다.
  func checkConnection() async -> ConnectionCheckResult? {
    await ready()
    guard let serverURL else { return nil }
    return await ThinkTodoCore.checkConnection(baseURL: serverURL, apiKey: apiKey, transport: transport)
  }

  /// 연결을 바꾸는 순서. 새 값을 저장하는 사이 옛 연결로 새 실행이 시작되거나, 옛 서버의 번호가 새 연결에 남지 않게 한다.
  /// 1. 옛 엔진을 잡아 두고 `sync`를 먼저 비운다: 이 뒤로는 옛 연결로 새 실행이 시작되지 않는다.
  /// 2. 받은 위치를 되돌린다: 옛 엔진에서 도는 pull은 응답을 받은 뒤 되돌려졌음을 보고 그 번호를 쓰지 않는다.
  ///    엔진이 없던 때(서버나 키가 없었음)는 저장소에서 직접 되돌린다.
  /// 3. `apply`로 새 값을 저장한다.
  /// 4. 새 연결을 조립한다.
  private func changeConnection(_ apply: () async -> Void) async {
    let old = sync
    sync = nil
    await resetPullPosition(of: old)
    await apply()
    assembleServerConnection()
  }

  /// 되돌리지 못해도(저장소에 쓰지 못함) 연결 변경은 끝낸다. 번호가 남을 뿐 데이터는 잃지 않는다.
  private func resetPullPosition(of engine: SyncEngine?) async {
    do {
      if let engine {
        try await engine.resetPullPosition()
      } else {
        try await store.setLastPulledSeq(0)
      }
    } catch {
      // 위의 이유로 삼킨다.
    }
  }

  private func beginChange() async {
    if changeInProgress {
      await withCheckedContinuation { changeWaiters.append($0) }
    } else {
      changeInProgress = true
    }
  }

  /// 기다리던 변경이 있으면 `changeInProgress`를 켠 채로 그쪽에 넘긴다.
  private func endChange() {
    if changeWaiters.isEmpty {
      changeInProgress = false
    } else {
      changeWaiters.removeFirst().resume()
    }
  }

  private func loadSavedKey() async {
    let saved = Self.normalizedKey(await keyStore.load())
    apiKey = saved
    hasAPIKey = saved != nil
    assembleServerConnection()
  }

  /// 앞뒤 공백을 뗀 키. 비면 nil.
  nonisolated static func normalizedKey(_ text: String?) -> String? {
    guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
    return trimmed
  }

  /// 모드에 맞는 알림 센터. 어떤 모드로 만들어도 XCTest 아래(macOS 테스트는 실제 앱이 호스트로 뜬다)에서는 가짜를 쓴다.
  nonisolated static func makeNotificationCenter(
    for mode: Mode, processEnvironment: [String: String] = ProcessInfo.processInfo.environment
  ) -> any NotificationCenterClient {
    if mode == .test || processEnvironment["XCTestConfigurationFilePath"] != nil {
      return InMemoryNotificationCenter()
    }
    return SystemNotificationCenter()
  }

  /// `http://host:port` 모양의 원점만 남긴다. 경로, 쿼리, 사용자 정보는 버린다. http·https와 호스트가 없으면 nil.
  nonisolated static func origin(of url: URL) -> URL? {
    guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
      let host = url.host(percentEncoded: false), !host.isEmpty
    else { return nil }
    var components = URLComponents()
    components.scheme = scheme
    components.host = host
    components.port = url.port
    return components.url
  }

  /// `serverURL`과 키에 맞춰 `sync`를 다시 만든다. 둘 중 하나라도 없으면 비운다.
  private func assembleServerConnection() {
    guard let serverURL, let apiKey else {
      sync = nil
      return
    }
    // baseURL은 서버 원점이다(`/api/v1`은 코어가 붙인다).
    sync = SyncEngine(store: store, api: HTTPSyncAPI(baseURL: serverURL, apiKey: apiKey, transport: transport))
  }
}

/// 테스트 중에는 어떤 요청도 밖으로 나가지 않는다.
private struct UnreachableTransport: HTTPTransport {
  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    throw URLError(.notConnectedToInternet)
  }
}
