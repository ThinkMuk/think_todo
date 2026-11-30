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

  init(environment: AppEnvironment, scheduler: SyncScheduler) {
    self.environment = environment
    self.scheduler = scheduler
    serverText = environment.serverURL?.absoluteString ?? ""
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
    guard let date else { return "동기화한 적 없음" }
    return date.formatted(
      Date.FormatStyle().month().day().hour().minute().locale(Locale(identifier: "ko_KR")))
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

  /// 입력한 서버 주소와 키를 저장한다. 주소가 쓸 수 없는 값이면 키는 건드리지 않는다.
  func save() async {
    if serverTextIsEdited {
      await saveServer()
      guard errorMessage == nil else { return }
    }
    if keyTextIsEdited { await saveKey() }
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
        errorMessage = "http:// 또는 https://로 시작하는 서버 주소를 입력해 주세요."
        return
      }
    }
    if environment.serverURL != before { connectionDidChange() }
    serverText = environment.serverURL?.absoluteString ?? ""
    await refresh()
  }

  /// 입력한 키를 저장하고 입력칸을 비운다. 입력이 비어 있으면 아무것도 하지 않는다(지우기는 `clearKey()`).
  /// 키가 바뀌면 받은 위치가 처음으로 돌아가고 거절 표시가 풀린다. 같은 키를 다시 저장하면 아무것도 바뀌지 않는다.
  func saveKey() async {
    guard !isSavingKey, keyTextIsEdited else { return }
    isSavingKey = true
    defer { isSavingKey = false }
    let entered = keyText
    if await environment.setAPIKey(entered) { connectionDidChange() }
    // 저장하는 사이 더 입력했다면 그것은 남긴다.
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
