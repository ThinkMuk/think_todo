import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 실제 서버 없이 스케줄러의 결정만 보려고, 시도 하나하나의 결과를 정해 주는 연결.
/// `holdsRuns`가 켜져 있으면 `releaseHeldRun()`을 부를 때까지 동기화가 끝나지 않는다(진행 중인 동안의 요청을 보려는 용도).
@MainActor
final class FakeSyncConnection: SyncConnection {
  var serverURL: URL? = URL(string: "http://127.0.0.1:8080")
  /// 앞에서부터 하나씩 꺼내 쓴다. 비어 있으면 `.finished(.synced)`.
  var attempts: [SyncAttempt] = []
  var holdsRuns = false
  private(set) var runCount = 0
  private(set) var logoutCount = 0
  private var held: [CheckedContinuation<Void, Never>] = []

  func run() async -> SyncAttempt {
    runCount += 1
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
@MainActor
final class ManualClock {
  private var now: Duration = .zero
  private var sleepers: [(deadline: Duration, continuation: CheckedContinuation<Void, any Error>)] = []

  func sleep(for duration: Duration) async throws {
    let deadline = now + duration
    try await withCheckedThrowingContinuation { sleepers.append((deadline, $0)) }
  }

  /// 시간을 옮기며 마감이 된 것을 마감 순서대로 깨운다. 깨어난 일이 새로 `sleep`을 걸면 그것도 옮기는 시간 안에서 처리한다.
  func advance(by duration: Duration) async {
    await settle()  // 방금 요청한 일이 `sleep`을 걸 시간을 준다
    let target = now + duration
    while let index = sleepers.indices.filter({ sleepers[$0].deadline <= target }).min(by: {
      sleepers[$0].deadline < sleepers[$1].deadline
    }) {
      let next = sleepers.remove(at: index)
      now = max(now, next.deadline)
      next.continuation.resume()
      await settle()
    }
    now = target
  }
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
    connection.serverURL = URL(string: "http://192.168.0.2:8080")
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

  // MARK: - 실제 환경 연결

  @Test func environmentConnectionSkipsWithoutServerOrLogin() async throws {
    let environment = try AppEnvironment(mode: .test)
    let connection = EnvironmentSyncConnection(environment)

    // 서버 주소가 없다: 앱은 로컬로만 쓴다.
    #expect(connection.serverURL == nil)
    guard case .skipped = await connection.run() else {
      Issue.record("서버 주소가 없으면 건너뛰어야 한다")
      return
    }

    // 서버 주소는 있지만 로그인하지 않았다: 401과 다르다.
    #expect(await environment.setServerURL(URL(string: "http://127.0.0.1:8080")))
    #expect(connection.serverURL == URL(string: "http://127.0.0.1:8080"))
    guard case .skipped = await connection.run() else {
      Issue.record("로그인하지 않았으면 건너뛰어야 한다")
      return
    }
  }
}
