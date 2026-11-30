import Foundation
import Observation
import ThinkTodoCore

/// 설정 화면의 상태: 서버 주소, 로그인, 올리지 못한 변경 수와 마지막 동기화 시각.
///
/// 비밀번호는 저장하지 않는다. `login`이 인자로만 받아 `AuthClient`에 넘기고, 토큰은 `AuthClient`가 토큰 보관소에 둔다.
@MainActor @Observable
final class SettingsViewModel {
  private let environment: AppEnvironment
  let scheduler: SyncScheduler

  /// 입력 중인 서버 주소. 저장하기 전까지는 `environment.serverURL`과 다를 수 있다.
  var serverText: String
  private(set) var isLoggedIn = false
  /// 로컬에는 있는데 서버에 올리지 못한 레코드 수(미전송 + 읽을 수 없어 올릴 수 없는 것). 읽기 전이나 읽기 실패면 nil.
  private(set) var unsyncedCount: Int?
  private(set) var errorMessage: String?
  /// 서버 주소를 저장하는 중이다. 엔터와 버튼이 겹쳐 눌려도 한 번만 돈다.
  private(set) var isSavingServer = false

  init(environment: AppEnvironment, scheduler: SyncScheduler) {
    self.environment = environment
    self.scheduler = scheduler
    serverText = environment.serverURL?.absoluteString ?? ""
  }

  var hasServer: Bool { environment.serverURL != nil }
  var notifications: MorningNotificationModel { environment.notifications }
  /// 저장된 서버 주소. 입력 중인 `serverText`와 다를 수 있다. 없으면 빈 문자열.
  var savedServerText: String { environment.serverURL?.absoluteString ?? "" }
  var serverTextIsEdited: Bool { Self.trimmed(serverText) != savedServerText }
  var isSyncing: Bool { scheduler.isSyncing }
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
    isLoggedIn = await environment.auth?.isLoggedIn ?? false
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

  // MARK: - 서버 주소

  /// 입력한 주소를 저장한다. 비어 있으면 서버 연결을 끊는다(앱은 로컬로만 쓴다). 서버가 바뀌면 토큰은 지워지고
  /// 받은 위치도 처음으로 돌아간다(다른 서버의 번호는 뜻이 없다). 로컬 데이터와 올리지 못한 변경은 그대로다.
  func saveServer() async {
    guard !isSavingServer else { return }
    isSavingServer = true
    defer { isSavingServer = false }
    let before = environment.serverURL
    // 바꾸는 사이 끝나는 옛 서버의 401이 새 연결을 건드리지 않게 먼저 알리고, 바뀐 뒤 한 번 더 알린다.
    scheduler.serverDidChange()
    let text = Self.trimmed(serverText)
    if text.isEmpty {
      await environment.setServerURL(nil)
    } else {
      guard let url = URL(string: text), await environment.setServerURL(url) else {
        errorMessage = "http:// 또는 https://로 시작하는 서버 주소를 입력해 주세요."
        return
      }
    }
    if environment.serverURL != before { scheduler.serverDidChange() }
    serverText = environment.serverURL?.absoluteString ?? ""
    await refresh()
  }

  // MARK: - 로그인

  /// 성공하면 로그인 요청을 거두고 곧바로 동기화한다. 실패하면 이유를 `errorMessage`에 두고 `false`.
  func login(username: String, password: String) async -> Bool {
    guard let auth = environment.auth else {
      errorMessage = "먼저 서버 주소를 저장해 주세요."
      return false
    }
    do {
      try await auth.login(username: username, password: password)
    } catch let error as APIError {
      errorMessage = Self.message(for: error)
      return false
    } catch {
      errorMessage = "로그인하지 못했습니다."
      return false
    }
    // 새 세션이 시작됐다: 로그인 전에 시작한 실행의 401이 방금 받은 토큰을 지우지 않도록 먼저 알린다.
    scheduler.didLogIn()
    await refresh()
    return true
  }

  /// 토큰을 지우고 받은 위치를 처음으로 되돌린다. 로컬 데이터와 올리지 못한 변경은 그대로 두고, 다시 로그인하면
  /// 서버의 전체를 처음부터 받아 병합한다.
  /// 스케줄러를 거쳐서, 도는 동기화가 그 때문에 401로 끝나도 로그인 화면을 요청하지 않게 한다.
  func logout() async {
    await scheduler.logout()
    await refresh()
  }

  // MARK: - 동기화

  func syncNow() {
    scheduler.syncNow()
  }

  // MARK: - 내부

  private static func trimmed(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private static func message(for error: APIError) -> String {
    switch error {
    case .unauthorized: "아이디 또는 비밀번호가 맞지 않습니다."
    case .offline: "서버에 연결할 수 없습니다. 주소와 네트워크를 확인해 주세요."
    case .server(let status): "서버에서 오류가 났습니다(\(status))."
    }
  }
}
