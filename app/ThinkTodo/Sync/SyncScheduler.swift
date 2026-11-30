import Foundation
import Observation
import ThinkTodoCore

/// 동기화 시도 한 번의 결과. 서버가 없거나 로그인하지 않아 시도하지 못한 것(`skipped`)은 서버가 거절한 것
/// (`.finished(.unauthorized)`)과 다르다. 앞의 것은 로컬로만 쓰는 정상 상태라 로그인 화면으로 보내지 않는다.
enum SyncAttempt {
  case skipped
  case finished(SyncEngine.Outcome)
}

/// 스케줄러가 서버에 대해 아는 것. 엔진은 서버 주소가 바뀔 때마다 새로 만들어지므로 구현은 시도마다 현재 것을 읽는다.
@MainActor
protocol SyncConnection {
  /// 지금 연결된 서버. 없으면 nil.
  var serverURL: URL? { get }
  /// 서버 주소가 없거나 로그인하지 않았으면 `.skipped`.
  func run() async -> SyncAttempt
  /// 저장된 토큰을 지운다. 로컬 데이터는 건드리지 않는다.
  func logout() async
}

/// `AppEnvironment`의 `sync`와 `auth`를 쓸 때마다 읽는 연결.
@MainActor
struct EnvironmentSyncConnection: SyncConnection {
  private let environment: AppEnvironment

  init(_ environment: AppEnvironment) {
    self.environment = environment
  }

  var serverURL: URL? { environment.serverURL }

  func run() async -> SyncAttempt {
    guard let sync = environment.sync, let auth = environment.auth, await auth.isLoggedIn else { return .skipped }
    return .finished(await sync.syncNow())
  }

  func logout() async {
    await environment.auth?.logout()
  }
}

/// 언제 동기화할지를 정한다. 동기화 자체(push, pull, 병합)는 코어 `SyncEngine`이 한다.
///
/// - 앞으로 나오면 곧바로 한 번 하고, 앞에 있는 동안 60초마다 한다(`appBecameActive`, `appEnteredBackground`).
/// - 로컬 변경은 2초 동안 모았다가 한 번 한다(`localChangeHappened`). 첫 변경이 창을 열고, 창 안의 변경은 같은 동기화에 실린다.
/// - 실행 중에 요청이 오면 겹쳐 시작하지 않고, 끝난 뒤 한 번 더 한다. 실행 중이던 것이 요청 직전의 변경을 못 실었을 수 있다.
///
/// 결과 처리: `.unauthorized`는 토큰을 지우고 로그인 화면을 요청한다(`loginRequested`). 오프라인은 조용히 넘기고 다음 기회에
/// 다시 한다. `.pushRejected`는 조용하지만 설정 화면에서 보이게 `lastOutcome`에 남는다.
@MainActor @Observable
final class SyncScheduler {
  /// 시간에 대한 모든 것. 테스트가 시계를 바꿔 끼운다.
  struct Timing: Sendable {
    var debounce: Duration = .seconds(2)
    var period: Duration = .seconds(60)
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var now: @Sendable () -> Date = { Date() }
  }

  private let connection: any SyncConnection
  private let timing: Timing

  /// 서버가 토큰을 거절해 로그인 화면이 필요하다. 화면이 보인 뒤 `dismissLoginRequest()`로 내린다.
  private(set) var loginRequested = false
  /// 마지막으로 서버와 맞춘 시각(`.synced`와 `.pushRejected`: pull까지 끝난 경우). 앱을 끄면 잊는다.
  private(set) var lastSyncedAt: Date?
  /// 마지막으로 시도한 결과. 건너뛴 시도는 남기지 않는다.
  private(set) var lastOutcome: SyncEngine.Outcome?
  private(set) var isSyncing = false
  /// 끝난 실행 수(건너뛴 것 포함). 화면이 숫자를 다시 읽는 신호로 쓴다.
  private(set) var finishedRuns = 0

  @ObservationIgnored private var needsAnotherRun = false
  @ObservationIgnored private var debounceTask: Task<Void, Never>?
  @ObservationIgnored private var periodicTask: Task<Void, Never>?

  init(connection: any SyncConnection, timing: Timing = Timing()) {
    self.connection = connection
    self.timing = timing
  }

  // MARK: - 신호

  /// 앞으로 나왔다. 곧바로 한 번 하고 앞에 있는 동안 주기적으로 한다.
  func appBecameActive() {
    periodicTask?.cancel()
    periodicTask = Task { [weak self] in
      while true {
        guard let self else { return }
        let period = self.timing.period
        let sleep = self.timing.sleep
        do { try await sleep(period) } catch { return }
        if Task.isCancelled { return }
        await self.runRequested()
      }
    }
    syncNow()
  }

  /// 뒤로 갔다. 주기 동기화를 멈춘다(2초 창이 열려 있으면 그것은 그대로 끝낸다).
  func appEnteredBackground() {
    periodicTask?.cancel()
    periodicTask = nil
  }

  /// 로컬 저장소가 바뀌었다. 창이 열려 있지 않으면 2초짜리 창을 연다.
  func localChangeHappened() {
    guard debounceTask == nil else { return }
    debounceTask = Task { [weak self] in
      guard let self else { return }
      let debounce = self.timing.debounce
      let sleep = self.timing.sleep
      try? await sleep(debounce)
      self.debounceTask = nil
      await self.runRequested()
    }
  }

  /// 지금 동기화한다(설정 화면의 버튼, 앞으로 나올 때). 이미 실행 중이면 끝난 뒤 한 번 더 한다.
  func syncNow() {
    Task { [weak self] in await self?.runRequested() }
  }

  /// 로그인에 성공했다. 로그인 요청을 거두고 곧바로 동기화한다.
  func didLogIn() {
    loginRequested = false
    syncNow()
  }

  func dismissLoginRequest() {
    loginRequested = false
  }

  // MARK: - 실행

  private func runRequested() async {
    if isSyncing {
      needsAnotherRun = true
      return
    }
    isSyncing = true
    repeat {
      needsAnotherRun = false
      let serverBefore = connection.serverURL
      let attempt = await connection.run()
      await handle(attempt, serverBefore: serverBefore)
      finishedRuns += 1
    } while needsAnotherRun
    isSyncing = false
  }

  private func handle(_ attempt: SyncAttempt, serverBefore: URL?) async {
    guard case .finished(let outcome) = attempt else { return }
    switch outcome {
    case .synced, .pushRejected:
      lastOutcome = outcome
      lastSyncedAt = timing.now()
    case .offline:
      lastOutcome = outcome
    case .unauthorized:
      // 도는 사이 서버 주소가 바뀌었다면 이 401은 옛 서버의 것이다(주소를 바꿀 때 토큰은 이미 지워졌다).
      guard connection.serverURL == serverBefore else { return }
      lastOutcome = outcome
      await connection.logout()
      loginRequested = true
    }
  }
}
