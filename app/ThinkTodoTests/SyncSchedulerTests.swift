import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 실제 서버 없이 스케줄러의 결정만 보려고, 시도 하나하나의 결과를 정해 주는 연결.
/// `holdsRuns`가 켜져 있으면 `releaseHeldRun()`을 부를 때까지 동기화가 끝나지 않는다(진행 중인 동안의 요청을 보려는 용도).
@MainActor
final class FakeSyncConnection: SyncConnection {
  /// 앞에서부터 하나씩 꺼내 쓴다. 비어 있으면 `.finished(.synced)`.
  var attempts: [SyncAttempt] = []
  var holdsRuns = false
  private(set) var runCount = 0
  private(set) var logoutCount = 0
  /// 시도마다 끝나기 전에 부른다(동기화가 도는 사이 저장소가 바뀌는 것을 흉내 낸다).
  var onRun: (@MainActor () async -> Void)?
  private var held: [CheckedContinuation<Void, Never>] = []

  func run() async -> SyncAttempt {
    runCount += 1
    await onRun?()
    if holdsRuns { await withCheckedContinuation { held.append($0) } }
    return attempts.isEmpty ? .finished(.synced) : attempts.removeFirst()
  }

  func logout() async {
    logoutCount += 1
  }

  /// 붙들려 있던 실행 하나(가장 먼저 붙든 것)를 끝낸다.
  func releaseHeldRun() {
    guard !held.isEmpty else { return }
    held.removeFirst().resume()
  }
}

/// 손으로 돌리는 시계. `advance(by:)`로 옮긴 만큼만 `sleep`이 깨어난다.
/// 실제 `Task.sleep`처럼 자고 있는 작업이 취소되면 `CancellationError`로 곧바로 깨어난다.
@MainActor
final class ManualClock {
  private var now: Duration = .zero
  private var nextID = 0
  private var sleepers: [Int: (deadline: Duration, continuation: CheckedContinuation<Void, any Error>)] = [:]

  /// 깨어나기를 기다리는 `sleep`의 수. 취소된 것은 빠진다.
  var sleeperCount: Int { sleepers.count }

  func sleep(for duration: Duration) async throws {
    let id = nextID
    nextID += 1
    let deadline = now + duration
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
        if Task.isCancelled {
          continuation.resume(throwing: CancellationError())
        } else {
          sleepers[id] = (deadline, continuation)
        }
      }
    } onCancel: {
      // 취소 알림은 메인 액터 밖에서 온다. 깨우기와 겹쳐도 한 번만 깨우도록 같은 액터에서 처리한다.
      Task { @MainActor in self.cancelSleeper(id) }
    }
  }

  private func cancelSleeper(_ id: Int) {
    sleepers.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError())
  }

  /// 시간을 옮기며 마감이 된 것을 마감 순서대로 깨운다. 깨어난 일이 새로 `sleep`을 걸면 그것도 옮기는 시간 안에서 처리한다.
  func advance(by duration: Duration) async {
    await settle()  // 방금 요청한 일이 `sleep`을 걸 시간을 준다
    let target = now + duration
    while let id = sleepers.filter({ $0.value.deadline <= target }).min(by: {
      ($0.value.deadline, $0.key) < ($1.value.deadline, $1.key)
    })?.key {
      let next = sleepers.removeValue(forKey: id)!
      now = max(now, next.deadline)
      next.continuation.resume()
      await settle()
    }
    now = target
  }
}

/// 테스트가 세는 값. `@MainActor` 클로저가 바꾼다.
@MainActor
final class Counter {
  var value = 0
}

/// 같은 메인 액터에서 도는 작업들이 하던 일을 마치게 한다.
@MainActor
func settle() async {
  for _ in 0..<60 { await Task.yield() }
}

@MainActor
@Suite struct SyncSchedulerTests {
  private let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)

  private func makeScheduler(
    _ connection: FakeSyncConnection, clock: ManualClock
  ) -> SyncScheduler {
    let now = fixedNow
    return SyncScheduler(
      connection: connection,
      timing: .init(sleep: { try await clock.sleep(for: $0) }, now: { now }))
  }

  // MARK: - 예약

  @Test func burstOfLocalChangesTriggersOneSync() async {
    let connection = FakeSyncConnection()
    let clock = ManualClock()
    let scheduler = makeScheduler(connection, clock: clock)

    for _ in 0..<5 { scheduler.localChangeHappened() }
    await settle()
    #expect(connection.runCount == 0)

    await clock.advance(by: .seconds(1))
    #expect(connection.runCount == 0)

    await clock.advance(by: .seconds(1))
    #expect(connection.runCount == 1)

    // 앞으로 나와 있지 않으니 주기 동기화는 없다.
    await clock.advance(by: .seconds(10))
    #expect(connection.runCount == 1)

    // 창이 닫힌 뒤의 변경은 새 창을 열어 한 번 더 동기화한다.
    scheduler.localChangeHappened()
    await clock.advance(by: .seconds(2))
    #expect(connection.runCount == 2)
  }

  @Test func foregroundSyncsImmediatelyAndEveryMinute() async {
    let connection = FakeSyncConnection()
    let clock = ManualClock()
    let scheduler = makeScheduler(connection, clock: clock)

    scheduler.appBecameActive()
    await settle()
    #expect(connection.runCount == 1)

    await clock.advance(by: .seconds(59))
    #expect(connection.runCount == 1)
    await clock.advance(by: .seconds(1))
    #expect(connection.runCount == 2)
    await clock.advance(by: .seconds(60))
    #expect(connection.runCount == 3)

    scheduler.appEnteredBackground()
    await clock.advance(by: .seconds(180))
    #expect(connection.runCount == 3)
  }

  @Test func changeDuringSyncTriggersOneMoreRunAfterIt() async {
    let connection = FakeSyncConnection()
    connection.holdsRuns = true
    let clock = ManualClock()
    let scheduler = makeScheduler(connection, clock: clock)

    scheduler.appBecameActive()
    await settle()
    #expect(connection.runCount == 1)
    #expect(scheduler.isSyncing)

    scheduler.localChangeHappened()
    scheduler.localChangeHappened()
    await clock.advance(by: .seconds(2))
    #expect(connection.runCount == 1, "진행 중인 동기화와 겹쳐 시작하지 않는다")

    connection.releaseHeldRun()
    await settle()
    #expect(connection.runCount == 2, "끝난 뒤 한 번 더 한다")

    connection.releaseHeldRun()
    await settle()
    #expect(connection.runCount == 2)
    #expect(!scheduler.isSyncing)
  }

  // MARK: - 결과 처리

  @Test func unauthorizedOutcomeRequestsLogin() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())

    scheduler.appBecameActive()
    await settle()

    #expect(scheduler.loginRequested)
    #expect(connection.logoutCount == 1, "토큰을 지운다")
    #expect(scheduler.lastSyncedAt == nil)

    scheduler.dismissLoginRequest()
    #expect(!scheduler.loginRequested)
  }

  @Test func offlineOutcomeIsSilent() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.offline)]
    let clock = ManualClock()
    let scheduler = makeScheduler(connection, clock: clock)

    scheduler.appBecameActive()
    await settle()

    #expect(!scheduler.loginRequested)
    #expect(connection.logoutCount == 0)
    #expect(scheduler.lastSyncedAt == nil)
    #expect(scheduler.lastOutcome == .offline)

    // 다음 기회에 다시 한다.
    await clock.advance(by: .seconds(60))
    #expect(connection.runCount == 2)
    #expect(scheduler.lastOutcome == .synced)
  }

  @Test func syncedAndRejectedOutcomesRecordTheTime() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.synced), .finished(.pushRejected)]
    let scheduler = makeScheduler(connection, clock: ManualClock())

    scheduler.syncNow()
    await settle()
    #expect(scheduler.lastSyncedAt == fixedNow)
    #expect(scheduler.lastOutcome == .synced)
    #expect(scheduler.finishedRuns == 1)

    scheduler.syncNow()
    await settle()
    #expect(scheduler.lastOutcome == .pushRejected)
    #expect(!scheduler.loginRequested, "거절은 조용히 설정 화면의 숫자로만 보인다")
    #expect(scheduler.lastSyncedAt == fixedNow)
    #expect(scheduler.finishedRuns == 2)
  }

  @Test func skippedRunDoesNotRequestLoginOrRecordTime() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.skipped]
    let scheduler = makeScheduler(connection, clock: ManualClock())

    scheduler.appBecameActive()
    await settle()

    #expect(connection.runCount == 1)
    #expect(!scheduler.loginRequested)
    #expect(connection.logoutCount == 0)
    #expect(scheduler.lastSyncedAt == nil)
    #expect(scheduler.lastOutcome == nil)
  }

  @Test func unauthorizedFromAReplacedServerIsIgnored() async {
    let connection = FakeSyncConnection()
    connection.holdsRuns = true
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())

    scheduler.appBecameActive()
    await settle()
    // 동기화가 도는 사이 서버 주소가 바뀌었다. 옛 서버의 401은 새 연결과 상관없다.
    scheduler.serverDidChange()
    connection.releaseHeldRun()
    await settle()

    #expect(!scheduler.loginRequested)
    #expect(connection.logoutCount == 0)
  }

  @Test func loggingInClearsTheRequestAndSyncs() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()
    #expect(scheduler.loginRequested)
    #expect(connection.runCount == 1)

    scheduler.didLogIn()
    await settle()

    #expect(!scheduler.loginRequested)
    #expect(connection.runCount == 2)
    #expect(scheduler.lastOutcome == .synced)
  }

  // MARK: - 세션 세대 (로그아웃, 다시 로그인, 서버 주소 변경과 겹친 401)

  @Test func logoutDuringASyncDoesNotRequestLogin() async {
    let connection = FakeSyncConnection()
    connection.holdsRuns = true
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()
    #expect(scheduler.isSyncing)

    // 사용자가 동기화 중에 로그아웃했다. 그 때문에 끝나는 실행의 401은 서버 거절이 아니다.
    await scheduler.logout()
    connection.releaseHeldRun()
    await settle()

    #expect(!scheduler.loginRequested)
    #expect(connection.logoutCount == 1, "사용자의 로그아웃 한 번뿐이다")
    #expect(scheduler.lastOutcome == nil)
  }

  @Test func aSessionLoggedInRightAfterLogoutIsNotWipedByTheStaleRun() async {
    let connection = FakeSyncConnection()
    connection.holdsRuns = true
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()

    await scheduler.logout()
    connection.holdsRuns = false
    scheduler.didLogIn()  // 곧바로 다시 로그인했다
    connection.releaseHeldRun()  // 이제야 옛 세션의 401이 돌아온다
    await settle()

    #expect(connection.logoutCount == 1, "새 세션의 토큰을 지우지 않는다")
    #expect(!scheduler.loginRequested)
    #expect(scheduler.lastOutcome == .synced, "로그인 직후의 동기화는 정상으로 끝난다")
  }

  @Test func loginLogoutAndServerChangeEachStartANewSession() async {
    let scheduler = makeScheduler(FakeSyncConnection(), clock: ManualClock())
    let start = scheduler.sessionGeneration

    scheduler.didLogIn()
    let afterLogin = scheduler.sessionGeneration
    #expect(afterLogin != start)

    await scheduler.logout()
    let afterLogout = scheduler.sessionGeneration
    #expect(afterLogout != afterLogin)

    scheduler.serverDidChange()
    #expect(scheduler.sessionGeneration != afterLogout)
  }

  @Test func aSessionExpiredWithoutUserActionStillRequestsLogin() async {
    // 세대가 그대로인 401은 서버가 토큰을 거절한 것이다.
    let connection = FakeSyncConnection()
    connection.holdsRuns = true
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()
    connection.releaseHeldRun()
    await settle()

    #expect(scheduler.loginRequested)
    #expect(connection.logoutCount == 1)
  }

  // MARK: - 앞으로 나옴 신호

  @Test func consecutiveForegroundSignalsSyncOnce() async {
    let connection = FakeSyncConnection()
    let scheduler = makeScheduler(connection, clock: ManualClock())

    scheduler.appBecameActive()
    scheduler.appBecameActive()
    await settle()

    #expect(connection.runCount == 1)
  }

  @Test func foregroundSignalDuringARunDoesNotQueueAnotherRun() async {
    let connection = FakeSyncConnection()
    connection.holdsRuns = true
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()
    #expect(scheduler.isSyncing)

    scheduler.appBecameActive()
    connection.releaseHeldRun()
    await settle()

    #expect(connection.runCount == 1)
    #expect(!scheduler.isSyncing)
  }

  @Test func foregroundAgainAfterTheRunFinishedSyncsAgain() async {
    let connection = FakeSyncConnection()
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()
    #expect(connection.runCount == 1)

    scheduler.appBecameActive()  // 창을 다시 눌러 앞으로 나왔다(macOS)
    await settle()
    #expect(connection.runCount == 2)
  }

  // MARK: - 거절 알림

  @Test func rejectedNoticeSurvivesOfflineAndUnauthorizedUntilSynced() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.pushRejected), .finished(.offline), .finished(.unauthorized), .finished(.synced)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    #expect(!scheduler.hasRejectedChanges)

    scheduler.syncNow()
    await settle()
    #expect(scheduler.hasRejectedChanges)

    scheduler.syncNow()
    await settle()
    #expect(scheduler.lastOutcome == .offline)
    #expect(scheduler.hasRejectedChanges, "오프라인이 알림을 지우지 않는다")

    scheduler.syncNow()
    await settle()
    #expect(scheduler.loginRequested)
    #expect(scheduler.hasRejectedChanges, "401도 알림을 지우지 않는다")
    scheduler.dismissLoginRequest()

    scheduler.syncNow()
    await settle()
    #expect(scheduler.lastOutcome == .synced)
    #expect(!scheduler.hasRejectedChanges, "서버와 맞으면 거둔다")
  }

  // MARK: - 시계와 수명

  @Test func droppedSchedulerStopsItsPeriodicSync() async {
    let connection = FakeSyncConnection()
    let clock = ManualClock()
    var scheduler: SyncScheduler? = makeScheduler(connection, clock: clock)
    weak let released = scheduler
    scheduler?.appBecameActive()
    await settle()
    #expect(connection.runCount == 1)

    // 창이 닫혀 스케줄러가 사라졌다. 잠자는 주기 작업이 붙들고 있으면 안 된다.
    scheduler = nil
    await settle()
    #expect(released == nil)
    await clock.advance(by: .seconds(180))
    #expect(connection.runCount == 1)
  }

  @Test func enteringBackgroundCancelsThePendingPeriodicSleep() async {
    let connection = FakeSyncConnection()
    let clock = ManualClock()
    let scheduler = makeScheduler(connection, clock: clock)
    scheduler.appBecameActive()
    await settle()
    #expect(clock.sleeperCount == 1)

    scheduler.appEnteredBackground()
    await settle()
    #expect(clock.sleeperCount == 0, "취소가 자는 작업을 깨운다")
    await clock.advance(by: .seconds(180))
    #expect(connection.runCount == 1)
  }

  // MARK: - 끝난 실행 알림

  @Test func listenersHearAboutEveryRunThatReachedTheEngine() async {
    let connection = FakeSyncConnection()
    connection.attempts = [
      .finished(.synced), .skipped, .finished(.offline), .finished(.unauthorized), .finished(.pushRejected),
      .finished(.synced),
    ]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    let heard = Counter()
    let listener = Task { await scheduler.forEachFinishedRun { heard.value += 1 } }
    await settle()

    for _ in 0..<5 {
      scheduler.syncNow()
      await settle()
    }
    // 엔진은 쪽마다 저장소에 병합하므로 중간에 끊겨 offline이나 unauthorized로 끝나도 저장소는 바뀌어 있을 수 있다.
    // 엔진이 돌지 않은 skipped만 빼고 모두 알린다: synced, offline, unauthorized(로그인 요청), pushRejected.
    #expect(heard.value == 4)
    scheduler.dismissLoginRequest()

    listener.cancel()
    await listener.value
    scheduler.syncNow()  // 여섯째: synced
    await settle()
    #expect(connection.runCount == 6)
    #expect(heard.value == 4, "취소한 뒤로는 듣지 않는다")
  }

  @Test func everyListenerHearsEachFinishedRun() async {
    let connection = FakeSyncConnection()
    let scheduler = makeScheduler(connection, clock: ManualClock())
    let first = Counter()
    let second = Counter()
    let listeners = [
      Task { await scheduler.forEachFinishedRun { first.value += 1 } },
      Task { await scheduler.forEachFinishedRun { second.value += 1 } },
    ]
    await settle()

    scheduler.syncNow()
    await settle()

    #expect(first.value == 1)
    #expect(second.value == 1)
    for listener in listeners { listener.cancel() }
  }

  // MARK: - 실제 환경 연결

  @Test func environmentConnectionSkipsWithoutServerOrLogin() async throws {
    let environment = try AppEnvironment(mode: .test)
    let connection = EnvironmentSyncConnection(environment)

    // 서버 주소가 없다: 앱은 로컬로만 쓴다.
    #expect(environment.serverURL == nil)
    guard case .skipped = await connection.run() else {
      Issue.record("서버 주소가 없으면 건너뛰어야 한다")
      return
    }

    // 서버 주소는 있지만 로그인하지 않았다: 401과 다르다.
    #expect(await environment.setServerURL(URL(string: "http://127.0.0.1:8080")))
    #expect(environment.serverURL == URL(string: "http://127.0.0.1:8080"))
    guard case .skipped = await connection.run() else {
      Issue.record("로그인하지 않았으면 건너뛰어야 한다")
      return
    }
  }
}
