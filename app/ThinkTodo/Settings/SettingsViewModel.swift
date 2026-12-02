import Foundation
import Observation
import ThinkTodoCore

/// 설정 화면의 상태: 서버 주소, 서버 키, 올리지 못한 변경 수와 마지막 동기화 시각.
///
/// 키는 입력하는 동안만 `keyText`에 있고 저장하면 비운다. 저장된 키는 화면에 올리지 않고 있는지(`hasKey`)만 안다.
/// 키 값은 메시지나 오류에 넣지 않는다.
@MainActor @Observable
final class SettingsViewModel {
  private let environment: AppEnvironment
  let scheduler: SyncScheduler

  /// 입력 중인 서버 주소. 저장하기 전까지는 `environment.serverURL`과 다를 수 있다.
  var serverText: String
  /// 입력 중인 키. 저장하면 비운다. 비어 있으면 키를 바꾸지 않는다(지우려면 `clearKey()`).
  var keyText = ""
  /// 로컬에는 있는데 서버에 올리지 못한 레코드 수(미전송 + 읽을 수 없어 올릴 수 없는 것). 읽기 전이나 읽기 실패면 nil.
  private(set) var unsyncedCount: Int?
  private(set) var errorMessage: String?
  /// 서버 주소를 저장하는 중이다. 엔터와 버튼이 겹쳐 눌려도 한 번만 돈다.
  private(set) var isSavingServer = false
  private(set) var isSavingKey = false
  private(set) var isCheckingConnection = false
  /// 마지막 "연결 확인"의 결과 문장. 키나 주소를 바꾸면 지운다.
  private(set) var connectionMessage: String?
  #if os(macOS)
    /// 채용공고(사람인) 키. 서버 키와 따로 저장하고 확인한다.
    let saramin: SaraminKeyModel
  #endif

  init(environment: AppEnvironment, scheduler: SyncScheduler) {
    self.environment = environment
    self.scheduler = scheduler
    serverText = environment.serverURL?.absoluteString ?? ""
    #if os(macOS)
      saramin = SaraminKeyModel(
        keyStore: environment.feeds.saraminKeyStore, fetcher: environment.feeds.fetcher)
    #endif
  }

  var hasServer: Bool { environment.serverURL != nil }
  /// 저장된 키가 있다. 값은 알려 주지 않는다.
  var hasKey: Bool { environment.hasAPIKey }
  var notifications: MorningNotificationModel { environment.notifications }
  /// 저장된 서버 주소. 입력 중인 `serverText`와 다를 수 있다. 없으면 빈 문자열.
  var savedServerText: String { environment.serverURL?.absoluteString ?? "" }
  var serverTextIsEdited: Bool { Self.trimmed(serverText) != savedServerText }
  var keyTextIsEdited: Bool { !Self.trimmed(keyText).isEmpty }
  /// 저장하지 않은 입력이 있다.
  var hasUnsavedEdits: Bool { serverTextIsEdited || keyTextIsEdited }
  var isSaving: Bool { isSavingServer || isSavingKey }
  /// 저장된 주소나 입력 중인 주소가 암호화하지 않은 http이고 바깥 네트워크를 가리킨다. 저장을 막지는 않고 알리기만 한다.
  /// 입력을 안전한 주소로 고쳐도 저장하기 전까지는 저장된 주소로 키가 나가므로 경고가 남는다.
  var showsPlaintextWarning: Bool {
    Self.sendsKeyInPlaintext(to: savedServerText) || Self.sendsKeyInPlaintext(to: serverText)
  }
  /// 서버 주소와 키가 모두 있어 동기화할 수 있다.
  var canSync: Bool { hasServer && hasKey }
  var isSyncing: Bool { scheduler.isSyncing }
  /// 서버가 지금의 키를 거절했다.
  var keyRejected: Bool { scheduler.keyRejected }
  var lastSyncedText: String { Self.lastSyncedText(scheduler.lastSyncedAt) }
  /// 마지막 동기화에서 서버가 형식 오류로 거절한 변경이 있었다. 다시 해도 같은 결과라 숫자와 함께 알린다.
  var hasRejectedChanges: Bool { scheduler.hasRejectedChanges }

  /// "11월 30일 오후 3:05"처럼 한국어로 보인다. 아직 없으면 그렇게 알린다.
  nonisolated static func lastSyncedText(_ date: Date?) -> String {
    guard let date else { return "아직 동기화하지 않았어요" }
    return date.formatted(
      Date.FormatStyle().month().day().hour().minute().locale(Locale(identifier: "ko_KR")))
  }

  /// 이 주소로 키를 보내면 암호화 없이 바깥 네트워크로 나간다: 스킴이 http이고 호스트가 이 기기나 사설망이 아니다.
  /// 이 기기(`localhost`, 127.0.0.0/8, `::1`), 사설 IPv4(10/8, 172.16/12, 192.168/16), 링크 로컬(169.254/16, `fe80::/10`),
  /// 사설 IPv6(`fc00::/7`), `.local` 이름은 경고하지 않는다. https나 비었거나 읽을 수 없는 주소도 아니다.
  /// 숫자 네 마디가 아닌 이름은 이름으로 본다(`192.168.0.2.example.com`은 바깥이다).
  nonisolated static func sendsKeyInPlaintext(to text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed), url.scheme?.lowercased() == "http", var host = url.host?.lowercased() else {
      return false
    }
    if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
    if host.hasSuffix(".") { host.removeLast() }
    return !isThisDeviceOrLocalNetwork(host: host)
  }

  private nonisolated static func isThisDeviceOrLocalNetwork(host: String) -> Bool {
    if host == "localhost" || host.hasSuffix(".local") { return true }
    if host.contains(":") { return isLocalIPv6(host) }
    let parts = host.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return false }
    // 앞에 0이 붙은 마디(`010`)는 8진수로 읽는 해석기도 있어 다른 주소가 될 수 있다. 이름으로 본다.
    let octets = parts.compactMap { part in
      part.allSatisfy(\.isASCII) && part.allSatisfy(\.isNumber) && (part == "0" || !part.hasPrefix("0"))
        ? UInt8(part) : nil
    }
    guard octets.count == 4 else { return false }
    switch (octets[0], octets[1]) {
    case (127, _), (10, _), (192, 168), (169, 254): return true
    case (172, 16...31): return true
    default: return false
    }
  }

  /// `::1`, `fe80::/10`(링크 로컬), `fc00::/7`(사설).
  private nonisolated static func isLocalIPv6(_ host: String) -> Bool {
    if host == "::1" { return true }
    guard let first = host.split(separator: ":", omittingEmptySubsequences: false).first,
      let head = UInt16(first, radix: 16)
    else { return false }
    return (0xfe80...0xfebf).contains(head) || (0xfc00...0xfdff).contains(head)
  }

  // MARK: - 읽기

  func refresh() async {
    await environment.ready()
    do {
      let pending = try await environment.store.pending(limit: .max).count
      let unreadable = try await environment.store.unreadableRecordIDs().count
      unsyncedCount = pending + unreadable
    } catch {
      unsyncedCount = nil
    }
  }

  func dismissError() {
    errorMessage = nil
  }

  // MARK: - 저장

  /// 입력한 서버 주소와 키를 저장한다. 둘 다 바뀌었으면 한 번의 변경으로 함께 저장한다(옛 키가 새 주소로 나가지 않게).
  /// 주소가 쓸 수 없는 값이면 키는 건드리지 않는다.
  func save() async {
    switch (serverTextIsEdited, keyTextIsEdited) {
    case (true, true): await saveServerAndKey()
    case (true, false): await saveServer()
    case (false, true): await saveKey()
    case (false, false): break
    }
  }

  /// 입력한 주소를 저장한다. 비어 있으면 서버 연결을 끊는다(앱은 로컬로만 쓴다). 주소가 바뀌면 받은 위치가
  /// 처음으로 돌아간다(다른 서버의 번호는 뜻이 없다). 키는 그대로이고, 로컬 데이터와 올리지 못한 변경도 그대로다.
  func saveServer() async {
    guard !isSavingServer else { return }
    isSavingServer = true
    defer { isSavingServer = false }
    let before = environment.serverURL
    let text = Self.trimmed(serverText)
    if text.isEmpty {
      await environment.setServerURL(nil)
    } else {
      guard let url = URL(string: text), await environment.setServerURL(url) else {
        errorMessage = Self.unusableAddressMessage
        return
      }
    }
    if environment.serverURL != before { connectionDidChange() }
    serverText = environment.serverURL?.absoluteString ?? ""
    await refresh()
  }

  /// 입력한 키를 저장하고 입력칸을 비운다. 입력이 비어 있으면 아무것도 하지 않는다(지우기는 `clearKey()`).
  /// 키가 바뀌면 받은 위치가 처음으로 돌아가고 거절 표시가 풀린다. 같은 키를 다시 저장하면 아무것도 바뀌지 않는다.
  /// 키 보관소가 저장하지 못했으면 오류를 보이고 입력은 남긴다.
  /// 주소를 저장하는 중에는 하지 않는다(키와 함께 넘기는 지금의 주소가 그 사이 낡은 값이 되지 않게).
  func saveKey() async {
    guard !isSaving, keyTextIsEdited else { return }
    isSavingKey = true
    defer { isSavingKey = false }
    let entered = keyText
    if await applyConnection(url: environment.serverURL, key: entered) {
      // 저장하는 사이 더 입력했다면 그것은 남긴다.
      if keyText == entered { keyText = "" }
    }
    await refresh()
  }

  /// 입력한 주소와 키를 함께 저장한다(둘 다 바뀌었을 때). 어느 쪽이든 저장하지 못하면 둘 다 바뀌지 않고 입력이 남는다.
  private func saveServerAndKey() async {
    guard !isSaving else { return }
    isSavingServer = true
    isSavingKey = true
    defer {
      isSavingServer = false
      isSavingKey = false
    }
    let text = Self.trimmed(serverText)
    var url: URL?
    if !text.isEmpty {
      guard let parsed = URL(string: text) else {
        errorMessage = Self.unusableAddressMessage
        return
      }
      url = parsed
    }
    let entered = keyText
    guard await applyConnection(url: url, key: entered) else { return }
    serverText = environment.serverURL?.absoluteString ?? ""
    if keyText == entered { keyText = "" }
    await refresh()
  }

  /// 저장된 키를 지운다. 키가 없으면 서버가 있어도 동기화하지 않는다.
  func clearKey() async {
    guard !isSavingKey else { return }
    isSavingKey = true
    defer { isSavingKey = false }
    keyText = ""
    if await environment.setAPIKey(nil) { connectionDidChange() }
    await refresh()
  }

  /// 환경에 주소와 키를 함께 바꾸게 하고 결과를 화면에 반영한다. 바뀌었으면 스케줄러에 한 번 알린다.
  /// 저장하지 못했으면(쓸 수 없는 주소, 키 보관소 실패) 오류를 두고 `false`.
  private func applyConnection(url: URL?, key: String) async -> Bool {
    switch await environment.setConnection(url: url, key: key) {
    case .changed:
      connectionDidChange()
      return true
    case .unchanged:
      return true
    case .unusableAddress:
      errorMessage = Self.unusableAddressMessage
      return false
    case .keyNotStored:
      errorMessage = Self.keyNotStoredMessage
      return false
    }
  }

  /// 키나 주소가 바뀌었다: 스케줄러에 알리고(거절 해제, 동기화), 옛 연결의 확인 결과 문장을 거둔다.
  private func connectionDidChange() {
    connectionMessage = nil
    scheduler.connectionDidChange()
  }

  // MARK: - 연결 확인

  /// 저장된 서버 주소와 키로 서버에 닿는지, 키가 맞는지 확인하고 결과를 `connectionMessage`에 둔다.
  /// 입력 중인 값이 아니라 저장된 값을 확인한다. 확인하는 사이 키나 주소가 바뀌었다면 옛 연결의 결과라 버린다.
  /// 키가 맞으면(`.ok`) 거절 표시를 풀고 곧바로 동기화한다.
  func checkConnection() async {
    guard !isCheckingConnection else { return }
    isCheckingConnection = true
    defer { isCheckingConnection = false }
    connectionMessage = nil
    let generation = scheduler.sessionGeneration
    let result = await environment.checkConnection()
    guard !Task.isCancelled, generation == scheduler.sessionGeneration else { return }
    guard let result else {
      connectionMessage = "먼저 서버 주소를 저장해 주세요."
      return
    }
    connectionMessage = Self.message(for: result)
    if result == .ok { scheduler.connectionWasVerified(startedIn: generation) }
  }

  // MARK: - 동기화

  func syncNow() {
    scheduler.syncNow()
  }

  // MARK: - 내부

  private static let unusableAddressMessage = "http:// 또는 https://로 시작하는 서버 주소를 입력해 주세요."
  /// 키 값은 넣지 않는다.
  private static let keyNotStoredMessage = "키를 저장하지 못했습니다. 입력은 그대로 두었으니 다시 저장해 주세요."

  private static func trimmed(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// 키 값은 넣지 않는다.
  nonisolated static func message(for result: ConnectionCheckResult) -> String {
    switch result {
    case .ok: "서버에 연결됐고 키가 맞습니다."
    case .reachableWithoutKey: "서버에는 닿지만 키가 없습니다. 키를 저장해 주세요."
    case .keyRejected: "서버에 닿지만 키를 거절했습니다. 키가 서버와 같은지 확인해 주세요."
    case .unreachable: "서버에 닿지 않습니다. 주소와 네트워크를 확인해 주세요."
    case .serverError(let status): "서버에서 오류가 났습니다(\(status))."
    }
  }
}
