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
  /// 서버 주소가 없거나 로그인하지 않았으면 `.skipped`.
  func run() async -> SyncAttempt
  /// 저장된 토큰을 지우고 받은 위치를 처음으로 되돌린다. 로컬 데이터는 건드리지 않는다.
  func logout() async
}

/// `AppEnvironment`의 `sync`와 `auth`를 쓸 때마다 읽는 연결.
@MainActor
struct EnvironmentSyncConnection: SyncConnection {
  private let environment: AppEnvironment

  init(_ environment: AppEnvironment) {
    self.environment = environment
  }

  func run() async -> SyncAttempt {
    guard let sync = environment.sync, let auth = environment.auth, await auth.isLoggedIn else { return .skipped }
    return .finished(await sync.syncNow())
  }

  func logout() async {
    await environment.logout()
  }
}

/// 언제 동기화할지를 정한다. 동기화 자체(push, pull, 병합)는 코어 `SyncEngine`이 한다.
///
/// - 앞으로 나오면 곧바로 한 번 하고, 앞에 있는 동안 60초마다 한다(`appBecameActive`, `appEnteredBackground`).
/// - 로컬 변경은 2초 동안 모았다가 한 번 한다(`localChangeHappened`). 첫 변경이 창을 열고, 창 안의 변경은 같은 동기화에 실린다.
/// - 실행 중에 요청이 오면 겹쳐 시작하지 않고, 끝난 뒤 한 번 더 한다. 실행 중이던 것이 요청 직전의 변경을 못 실었을 수 있다.
///
/// 결과 처리: `.unauthorized`는 토큰을 지우고 로그인 화면을 요청한다(`loginRequested`). 오프라인은 조용히 넘기고 다음 기회에
/// 다시 한다. `.pushRejected`는 조용하지만 설정 화면에서 보이게 `hasRejectedChanges`에 남는다(서버와 맞을 때까지).
///
/// 세션 세대(`sessionGeneration`): 로그인, 로그아웃, 서버 주소 변경마다 올라간다. 실행은 시작할 때의 세대를 들고 있다가 끝났을 때
/// 달라져 있으면 그 `.unauthorized`를 무시한다(사용자의 로그아웃이나 옛 서버의 거절이 새 세션의 토큰을 지우지 않게).
@MainActor @Observable
final class SyncScheduler {
  /// 시간에 대한 모든 것. 테스트가 시계를 바꿔 끼운다.
  struct Timing: Sendable {
    var debounce: Duration = .seconds(2)
    var period: Duration = .seconds(60)
    var sleep: @MainActor @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var now: @Sendable () -> Date = { Date() }
  }

  private let connection: any SyncConnection
  private let timing: Timing
  /// 로컬 데이터가 바뀌었을 수 있을 때 부른다: 로컬 변경마다, 엔진이 돈 동기화 실행이 끝날 때마다(건너뛴 실행은 제외).
  /// 아침 알림과 위젯 갱신처럼 데이터가 바뀌면 다시 계산할 것들이 건다. 연달아 불릴 수 있으니 받는 쪽이 합친다.
  private let onDataChanged: @MainActor () -> Void

  /// 서버가 토큰을 거절해 로그인 화면이 필요하다. 화면이 보인 뒤 `dismissLoginRequest()`로 내린다.
  private(set) var loginRequested = false
  /// 마지막으로 서버와 맞춘 시각(`.synced`와 `.pushRejected`: pull까지 끝난 경우). 앱을 끄면 잊는다.
  private(set) var lastSyncedAt: Date?
  /// 마지막으로 시도한 결과. 건너뛴 시도는 남기지 않는다.
  private(set) var lastOutcome: SyncEngine.Outcome?
  /// 서버가 형식 오류로 거절한 변경이 있다. `.pushRejected`가 켜고, 서버와 다시 맞은 `.synced`가 끈다(오프라인이나 401로는 안 꺼진다).
  private(set) var hasRejectedChanges = false
  private(set) var isSyncing = false
  /// 끝난 실행 수(건너뛴 것 포함). 화면이 숫자를 다시 읽는 신호로 쓴다.
  private(set) var finishedRuns = 0

  /// 로그인, 로그아웃, 서버 주소 변경마다 올라가는 번호. 값 자체에는 뜻이 없고 같은지만 본다.
  @ObservationIgnored private(set) var sessionGeneration = 0

  @ObservationIgnored private var needsAnotherRun = false
  /// `syncNow()`가 예약한 시작이 아직 돌지 않았다. 앞으로 나옴 신호가 겹쳐 올 때 한 번만 시작하려고 본다.
  @ObservationIgnored private var startPending = false
  @ObservationIgnored private var debounceTask: Task<Void, Never>?
  @ObservationIgnored private var periodicTask: Task<Void, Never>?
  @ObservationIgnored private var runListeners: [Int: AsyncStream<Void>.Continuation] = [:]
  @ObservationIgnored private var nextListenerID = 0

  init(
    connection: any SyncConnection, timing: Timing = Timing(),
    onDataChanged: @escaping @MainActor () -> Void = {}
  ) {
    self.connection = connection
    self.timing = timing
    self.onDataChanged = onDataChanged
  }

  // MARK: - 신호

  /// 앞으로 나왔다. 곧바로 한 번 하고 앞에 있는 동안 주기적으로 한다.
  /// 시작이 이미 예약됐거나 실행 중이면 또 시작하지 않는다(앱을 켠 직후 신호가 겹쳐 와도 한 번이다).
  func appBecameActive() {
    periodicTask?.cancel()
    // 자는 동안 `self`를 붙들지 않는다: 창이 닫혀 스케줄러가 사라지면 다음 깨어남에서 끝난다.
    periodicTask = Task { [weak self, timing] in
      while true {
        do { try await timing.sleep(timing.period) } catch { return }
        guard let self else { return }
        await self.runRequested()
      }
    }
    guard !isSyncing, !startPending else { return }
    syncNow()
  }

  /// 뒤로 갔다. 주기 동기화를 멈춘다(2초 창이 열려 있으면 그것은 그대로 끝낸다).
  func appEnteredBackground() {
    periodicTask?.cancel()
    periodicTask = nil
  }

  /// 로컬 저장소가 바뀌었다. 창이 열려 있지 않으면 2초짜리 창을 연다.
  func localChangeHappened() {
    onDataChanged()
    guard debounceTask == nil else { return }
    debounceTask = Task { [weak self, timing] in
      try? await timing.sleep(timing.debounce)
      guard let self else { return }
      self.debounceTask = nil
      await self.runRequested()
    }
  }

  /// 지금 동기화한다(설정 화면의 버튼, 앞으로 나올 때). 이미 실행 중이면 끝난 뒤 한 번 더 한다.
  func syncNow() {
    startPending = true
    Task { [weak self] in
      self?.startPending = false
      await self?.runRequested()
    }
  }

  /// 로그인에 성공했다. 새 세션이 시작되므로 이전 세션에서 돌던 실행의 401은 무시된다. 로그인 요청을 거두고 곧바로 동기화한다.
  func didLogIn() {
    sessionGeneration += 1
    loginRequested = false
    syncNow()
  }

  /// 사용자가 로그아웃한다. 토큰을 지우는 사이와 지운 뒤 모두 새 세대라서, 도는 실행이 401로 끝나도 로그인 화면을 요청하거나
  /// 토큰을 또 지우지 않는다.
  func logout() async {
    sessionGeneration += 1
    await connection.logout()
    sessionGeneration += 1
  }

  /// 서버 주소가 바뀌었다(또는 바뀌려 한다). 옛 서버에서 도는 실행의 401은 새 연결과 상관없다.
  func serverDidChange() {
    sessionGeneration += 1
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
      let generation = sessionGeneration
      let attempt = await connection.run()
      await handle(attempt, startedIn: generation)
      if case .finished = attempt { onDataChanged() }
      finishedRuns += 1
      // 엔진은 쪽마다 저장소에 병합하므로 중간에 끊겨 offline이나 unauthorized로 끝나도 저장소는 바뀌어 있을 수 있다.
      // 엔진이 돌지 않은 skipped만 알리지 않는다.
      if case .finished = attempt {
        for listener in runListeners.values { listener.yield() }
      }
    } while needsAnotherRun
    isSyncing = false
  }

  private func handle(_ attempt: SyncAttempt, startedIn generation: Int) async {
    guard case .finished(let outcome) = attempt else { return }
    switch outcome {
    case .synced:
      lastOutcome = outcome
      lastSyncedAt = timing.now()
      hasRejectedChanges = false
    case .pushRejected:
      lastOutcome = outcome
      lastSyncedAt = timing.now()
      hasRejectedChanges = true
    case .offline:
      lastOutcome = outcome
    case .unauthorized:
      // 도는 사이 로그인, 로그아웃, 서버 주소 변경이 있었다면 이 401은 지난 세션의 것이다.
      guard generation == sessionGeneration else { return }
      lastOutcome = outcome
      await connection.logout()
      loginRequested = true
    }
  }

  // MARK: - 끝난 실행 알림

  /// 엔진이 돈 실행(skipped가 아닌 모든 결과)이 끝날 때마다 `body`를 부른다. 부르는 작업이 취소되면 끝난다.
  /// `body`가 도는 사이 끝난 실행은 하나로 합쳐 한 번만 알린다(`body`가 끝나면 그 뒤의 저장소를 읽으므로 빠지는 것은 없다).
  func forEachFinishedRun(_ body: @MainActor () async -> Void) async {
    let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    let id = nextListenerID
    nextListenerID += 1
    runListeners[id] = continuation
    defer { runListeners.removeValue(forKey: id) }
    for await _ in stream { await body() }
  }
}

extension SyncScheduler {
  /// 동기화 실행이 끝나면 하루, 달력, 관리 화면이 저장소를 다시 읽게 한다. 뷰가 `.task`로 건다(뷰가 사라지면 취소된다).
  /// 화면마다 저장소를 한 번 읽은 값을 들고 있어서, 다른 기기의 변경이 들어와도 이렇게 다시 읽기 전에는 낡은 채로 남는다.
  func reloadScreensOnFinishedRuns(day: DayViewModel, month: MonthViewModel, manage: ManageViewModel) async {
    await forEachFinishedRun {
      await day.load()
      await month.load()
      await manage.load()
    }
  }
}
