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
/// 서버 주소가 바뀌면 `auth`와 `sync`만 한 쌍으로 새로 만든다. 그래서 `SyncEngine`을 붙잡고 있는 쪽(A4의
/// `SyncScheduler`)은 인스턴스를 저장하지 말고 쓸 때마다 `sync`를 읽어야 한다.
@MainActor @Observable
final class AppEnvironment {
  /// 어떤 저장소와 토큰 보관소로 조립할지.
  enum Mode: Equatable {
    /// 실제 앱: 파일 저장소, 키체인.
    case persistent
    /// `-ThinkTodoInMemory` 실행 인자 또는 `THINKTODO_IN_MEMORY=1`: 할 일과 토큰을 메모리에만 둔다(UI 확인용).
    /// 서버 주소 설정은 그대로 읽고 쓴다.
    case inMemory
    /// 단위 테스트: 메모리 저장소, 메모리 토큰, 서버 주소 없음, 네트워크 전송 불가.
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
  /// 서버 주소가 없으면 nil. 로그인 화면은 먼저 주소를 받아야 한다.
  private(set) var auth: AuthClient?
  /// 서버 주소가 없으면 nil. 앱은 서버 없이도 로컬로 완전히 동작한다.
  private(set) var sync: SyncEngine?

  private let defaults: UserDefaults
  private let tokenStore: any TokenStore
  private let transport: any HTTPTransport

  /// 저장소를 열 수 없으면 던진다(앱은 오류 화면을 보인다).
  /// `transport`와 `tokenStore`는 테스트가 응답과 토큰 저장을 정해 끼우는 자리다. 비우면 모드가 정한 것을 쓴다.
  init(
    mode: Mode = .detected(), defaults: UserDefaults? = nil,
    transport: (any HTTPTransport)? = nil, tokenStore: (any TokenStore)? = nil
  ) throws {
    self.mode = mode
    switch mode {
    case .persistent:
      storeURL = SharedStoreLocation.url
      self.tokenStore = tokenStore ?? KeychainTokenStore()
      self.transport = transport ?? URLSessionTransport()
      self.defaults = defaults ?? SharedStoreLocation.userDefaults
    case .inMemory:
      storeURL = nil
      self.tokenStore = tokenStore ?? InMemoryTokenStore()
      self.transport = transport ?? URLSessionTransport()
      self.defaults = defaults ?? SharedStoreLocation.userDefaults
    case .test:
      storeURL = nil
      self.tokenStore = tokenStore ?? InMemoryTokenStore()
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
    assembleServerConnection()
  }

  /// 서버 주소를 바꾼다. `nil`은 서버 연결을 끊는다. 같은 주소면 아무것도 하지 않는다.
  /// 쓸 수 없는 주소(http·https가 아니거나 호스트가 없음)는 아무것도 바꾸지 않고 `false`를 돌려준다.
  ///
  /// 주소가 실제로 바뀌면 저장된 토큰을 지우고 받은 위치도 처음으로 되돌린다(`logout()`). 토큰은 이전 서버가 발급한 것이라,
  /// 두면 리프레시 토큰이 새 호스트로 나간다. 받은 번호도 이전 서버의 것이라 새 서버에서는 뜻이 없다.
  /// 옛 `AuthClient`를 먼저 로그아웃시킨다: 옛 서버로 가던 리프레시가 늦게 끝나도 새 연결의 토큰 보관소에 쓰지 못한다.
  @discardableResult
  func setServerURL(_ url: URL?) async -> Bool {
    let origin: URL?
    if let url {
      guard let normalized = Self.origin(of: url) else { return false }
      origin = normalized
    } else {
      origin = nil
    }
    guard origin != serverURL else { return true }

    // 옛 엔진이 아직 `sync`에 있을 때 되돌린다: 옛 서버 응답을 기다리는 옛 엔진이 그 번호를 다시 쓰지 못하게 한다.
    await logout()
    await tokenStore.save(nil)
    if let origin {
      defaults.set(origin.absoluteString, forKey: Self.serverURLKey)
    } else {
      defaults.removeObject(forKey: Self.serverURLKey)
    }
    serverURL = origin
    assembleServerConnection()
    return true
  }

  /// 로그아웃한다: 토큰을 지우고, 받은 위치(`lastPulledSeq`)를 처음으로 되돌려 다음 로그인 뒤 첫 pull이 서버의 전체를 받게 한다.
  /// 로컬 레코드와 올리지 못한 변경은 그대로다. 서버가 없어도 위치는 되돌린다.
  func logout() async {
    await auth?.logout()
    await resetPullPosition()
  }

  /// 되돌리지 못해도(저장소에 쓰지 못함) 로그아웃과 주소 변경은 끝낸다. 번호가 남을 뿐 데이터는 잃지 않는다.
  private func resetPullPosition() async {
    do {
      if let sync {
        try await sync.resetPullPosition()
      } else {
        try await store.setLastPulledSeq(0)
      }
    } catch {
      // 위의 이유로 삼킨다.
    }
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

  /// `serverURL`에 맞춰 `auth`와 `sync`를 한 쌍으로 다시 만든다. 주소가 없으면 둘 다 비운다.
  private func assembleServerConnection() {
    guard let serverURL else {
      auth = nil
      sync = nil
      return
    }
    // AuthClient와 HTTPSyncAPI의 baseURL은 둘 다 서버 원점이다(`/api/v1`은 코어가 붙인다).
    let auth = AuthClient(baseURL: serverURL, transport: transport, tokens: tokenStore)
    self.auth = auth
    sync = SyncEngine(store: store, api: HTTPSyncAPI(baseURL: serverURL, auth: auth))
  }
}

/// 테스트 중에는 어떤 요청도 밖으로 나가지 않는다.
private struct UnreachableTransport: HTTPTransport {
  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    throw URLError(.notConnectedToInternet)
  }
}
