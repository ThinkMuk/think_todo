import Foundation
import Observation
import Testing
import ThinkTodoCore
import os

@testable import ThinkTodo

/// 실제 서버 없이 스케줄러의 결정만 보려고, 시도 하나하나의 결과를 정해 주는 연결.
/// `holdsRuns`가 켜져 있으면 `releaseHeldRun()`을 부를 때까지 동기화가 끝나지 않는다(진행 중인 동안의 요청을 보려는 용도).
@MainActor
final class FakeSyncConnection: SyncConnection {
  /// 앞에서부터 하나씩 꺼내 쓴다. 비어 있으면 `.finished(.synced)`.
  var attempts: [SyncAttempt] = []
  var holdsRuns = false
  private(set) var runCount = 0
  /// 시도마다 끝나기 전에 부른다(동기화가 도는 사이 저장소가 바뀌는 것을 흉내 낸다).
  var onRun: (@MainActor () async -> Void)?
  private var held: [CheckedContinuation<Void, Never>] = []

  func run() async -> SyncAttempt {
    runCount += 1
    await onRun?()
    if holdsRuns { await withCheckedContinuation { held.append($0) } }
    return attempts.isEmpty ? .finished(.synced) : attempts.removeFirst()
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

/// 테스트가 옮기는 현재 시각(`Timing.now`는 `Sendable`이라 잠금으로 감싼다).
final class TestNow: Sendable {
  private let state: OSAllocatedUnfairLock<Date>
  init(_ date: Date) { state = OSAllocatedUnfairLock(initialState: date) }
  var value: Date { state.withLock { $0 } }
  func set(_ date: Date) { state.withLock { $0 = date } }
}

/// `SyncScheduler`의 `onSynced`가 받은 것을 모은다.
@MainActor
final class SyncReports {
  var items: [(SyncEngine.Outcome, Date)] = []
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

  @Test func unauthorizedOutcomeMarksTheKeyRejected() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    #expect(!scheduler.keyRejected)

    scheduler.appBecameActive()
    await settle()

    #expect(scheduler.keyRejected)
    #expect(scheduler.lastOutcome == .unauthorized)
    #expect(scheduler.lastSyncedAt == nil)
    #expect(!scheduler.isSyncing, "묻거나 막지 않는다: 동기화는 끝난 상태다")
  }

  @Test func offlineOutcomeIsSilent() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.offline)]
    let clock = ManualClock()
    let scheduler = makeScheduler(connection, clock: clock)

    scheduler.appBecameActive()
    await settle()

    #expect(!scheduler.keyRejected)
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
    #expect(!scheduler.keyRejected, "형식 오류로 거절된 변경은 키가 거절된 것과 다르다")
    #expect(scheduler.lastSyncedAt == fixedNow)
    #expect(scheduler.finishedRuns == 2)
  }

  @Test func skippedRunDoesNotMarkTheKeyRejectedOrRecordTime() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.skipped]
    let scheduler = makeScheduler(connection, clock: ManualClock())

    scheduler.appBecameActive()
    await settle()

    #expect(connection.runCount == 1)
    #expect(!scheduler.keyRejected, "키가 없어 건너뛴 것은 서버가 거절한 것이 아니다")
    #expect(scheduler.lastSyncedAt == nil)
    #expect(scheduler.lastOutcome == nil)
  }

  @Test func onlySyncedAndRejectedOutcomesAreReportedToTheHookWithTheTime() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.offline), .finished(.unauthorized), .skipped, .finished(.synced), .finished(.pushRejected)]
    let reports = SyncReports()
    let now = fixedNow
    let clock = ManualClock()
    let scheduler = SyncScheduler(
      connection: connection, timing: .init(sleep: { try await clock.sleep(for: $0) }, now: { now }),
      onSynced: { outcome, date in reports.items.append((outcome, date)) })

    for _ in 0..<5 {
      scheduler.syncNow()
      await settle()
    }

    #expect(reports.items.map(\.0) == [.synced, .pushRejected], "맞춘 결과만 알린다(오프라인, 거절, 건너뜀은 아니다)")
    #expect(reports.items.allSatisfy { $0.1 == fixedNow }, "`lastSyncedAt`과 같은 시각이다")
  }

  // MARK: - 거절된 키

  @Test func rejectedKeyStopsAutomaticSync() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized)]
    let clock = ManualClock()
    let scheduler = makeScheduler(connection, clock: clock)

    scheduler.appBecameActive()
    await settle()
    #expect(scheduler.keyRejected)
    #expect(connection.runCount == 1)

    // 60초 주기: 앞에 있는 동안 몇 번이 지나도 요청을 보내지 않는다.
    await clock.advance(by: .seconds(180))
    #expect(connection.runCount == 1)

    // 로컬 변경: 2초 창이 끝나도 보내지 않는다.
    scheduler.localChangeHappened()
    await clock.advance(by: .seconds(2))
    #expect(connection.runCount == 1)

    // 앞으로 나옴(창을 다시 눌렀다): 보내지 않는다.
    scheduler.appBecameActive()
    await settle()
    #expect(connection.runCount == 1)
    #expect(scheduler.keyRejected)
  }

  @Test func rejectedKeyIsShownNotAsked() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    let seen = OSAllocatedUnfairLock(initialState: false)
    // 화면은 이 값을 읽는 것으로 거절을 보인다. 바뀌면 관찰자에게 알려야 한다.
    withObservationTracking {
      _ = scheduler.keyRejected
    } onChange: {
      seen.withLock { $0 = true }
    }

    scheduler.appBecameActive()
    await settle()

    #expect(seen.withLock { $0 })
    #expect(scheduler.keyRejected)
    // 사용자가 무엇을 닫거나 답하지 않아도 다음 동기화는 그대로 할 수 있다.
    scheduler.syncNow()
    await settle()
    #expect(connection.runCount == 2)
    #expect(!scheduler.keyRejected)
  }

  @Test func manualSyncRunsEvenWhenRejected() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized), .finished(.synced)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()
    #expect(scheduler.keyRejected)
    #expect(connection.runCount == 1)

    scheduler.syncNow()
    await settle()

    #expect(connection.runCount == 2, "사용자가 누른 동기화는 거절 상태에서도 한 번 보낸다")
    #expect(!scheduler.keyRejected, "성공하면 거절이 풀린다")
    #expect(scheduler.lastOutcome == .synced)
  }

  @Test func aManualSyncThatIsRejectedAgainSendsOnlyOneRequest() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized), .finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()

    scheduler.syncNow()
    await settle()

    #expect(connection.runCount == 2)
    #expect(scheduler.keyRejected)
    #expect(!scheduler.isSyncing)
  }

  @Test func automaticRequestsQueuedDuringARunAreDroppedWhenItIsRejected() async {
    let connection = FakeSyncConnection()
    connection.holdsRuns = true
    connection.attempts = [.finished(.unauthorized)]
    let clock = ManualClock()
    let scheduler = makeScheduler(connection, clock: clock)
    scheduler.appBecameActive()
    await settle()
    #expect(scheduler.isSyncing)

    // 도는 사이 로컬 변경이 있었다(자동 요청). 이 실행이 거절로 끝나면 같은 키로 한 번 더 보내지 않는다.
    scheduler.localChangeHappened()
    await clock.advance(by: .seconds(2))
    connection.releaseHeldRun()
    await settle()

    #expect(connection.runCount == 1)
    #expect(scheduler.keyRejected)
    #expect(!scheduler.isSyncing)
  }

  @Test func aManualRequestQueuedDuringARunStillRunsAfterItIsRejected() async {
    let connection = FakeSyncConnection()
    connection.holdsRuns = true
    connection.attempts = [.finished(.unauthorized), .finished(.synced)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()

    scheduler.syncNow()
    await settle()
    connection.holdsRuns = false
    connection.releaseHeldRun()
    await settle()

    #expect(connection.runCount == 2)
    #expect(!scheduler.keyRejected)
    #expect(scheduler.lastOutcome == .synced)
  }

  @Test func offlineDoesNotClearTheRejectionButAnAcceptedPushDoes() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized), .finished(.offline), .finished(.pushRejected)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.syncNow()
    await settle()
    #expect(scheduler.keyRejected)

    scheduler.syncNow()
    await settle()
    #expect(scheduler.lastOutcome == .offline)
    #expect(scheduler.keyRejected, "서버에 닿지 못했으니 키가 맞는지는 모른다")

    scheduler.syncNow()
    await settle()
    #expect(!scheduler.keyRejected, "서버가 push를 읽고 형식만 거절했다면 키는 받아들인 것이다")
    #expect(scheduler.hasRejectedChanges)
  }

  // MARK: - 연결 변경 (키나 서버 주소가 바뀜)

  @Test func changingTheConnectionClearsTheRejection() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()
    #expect(scheduler.keyRejected)
    #expect(connection.runCount == 1)
    let before = scheduler.sessionGeneration

    scheduler.connectionDidChange()
    #expect(!scheduler.keyRejected, "바로 풀린다")
    #expect(scheduler.sessionGeneration != before)
    await settle()

    #expect(connection.runCount == 2, "새 연결로 동기화해 본다")
    #expect(scheduler.lastOutcome == .synced)
    #expect(!scheduler.keyRejected)
  }

  @Test func aRejectionFromBeforeTheKeyChangeIsIgnored() async {
    let connection = FakeSyncConnection()
    connection.holdsRuns = true
    // 옛 키로 나간 요청의 401이 키를 바꾼 뒤에 도착한다. 이어지는 새 연결의 실행은 서버에 닿지 못했다.
    connection.attempts = [.finished(.unauthorized), .finished(.offline)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()
    #expect(scheduler.isSyncing)

    scheduler.connectionDidChange()
    await settle()
    connection.holdsRuns = false
    connection.releaseHeldRun()
    await settle()

    #expect(connection.runCount == 2, "바뀐 연결로 한 번 더 돈다")
    #expect(scheduler.lastOutcome == .offline, "옛 키의 거절은 결과로 남지 않는다")
    #expect(!scheduler.keyRejected)
  }

  @Test func aRejectionOfTheCurrentKeyIsNotIgnored() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.connectionDidChange()
    await settle()
    // 위의 동기화는 바뀐 뒤에 시작했으므로 이번 401은 지금 키의 거절이다.
    #expect(connection.runCount == 1)
    #expect(scheduler.keyRejected)
  }

  /// 첫 실행이 `first`로 끝난다(현재 세대). 이어서 시작한 실행이 도는 사이 연결이 바뀌고, 그 실행이 바뀐 뒤에 `stale`로 끝난다.
  /// 옛 연결에서 시작한 두 번째 실행이 처리된 뒤의 스케줄러와, 첫 실행이 끝났을 때의 값을 돌려준다.
  private func schedulerAfterAStaleRun(
    first: SyncEngine.Outcome, stale: SyncEngine.Outcome
  ) async -> (scheduler: SyncScheduler, before: (lastSyncedAt: Date?, outcome: SyncEngine.Outcome?, rejected: Bool)) {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(first), .finished(stale), .skipped]
    let now = TestNow(fixedNow)
    let scheduler = SyncScheduler(connection: connection, timing: .init(now: { now.value }))
    scheduler.syncNow()
    await settle()
    let before = (scheduler.lastSyncedAt, scheduler.lastOutcome, scheduler.hasRejectedChanges)
    #expect(connection.runCount == 1)
    #expect(before.0 == fixedNow)

    connection.holdsRuns = true
    scheduler.syncNow()
    await settle()
    #expect(scheduler.isSyncing)
    scheduler.connectionDidChange()
    await settle()
    now.set(fixedNow.addingTimeInterval(500))
    connection.holdsRuns = false
    connection.releaseHeldRun()
    await settle()
    #expect(connection.runCount == 3, "옛 연결의 결과가 처리된 뒤 바뀐 연결로 한 번 더 돈다")
    return (scheduler, before)
  }

  @Test func aSyncedResultFromBeforeTheChangeChangesNothing() async {
    let (scheduler, before) = await schedulerAfterAStaleRun(first: .pushRejected, stale: .synced)
    #expect(before.rejected)

    #expect(scheduler.lastSyncedAt == before.lastSyncedAt, "옛 연결과 맞춘 시각은 남기지 않는다")
    #expect(scheduler.lastOutcome == before.outcome)
    #expect(scheduler.hasRejectedChanges, "옛 서버와 맞았다고 새 서버의 거절 알림을 끄지 않는다")
  }

  @Test func aPushRejectedResultFromBeforeTheChangeChangesNothing() async {
    let (scheduler, before) = await schedulerAfterAStaleRun(first: .synced, stale: .pushRejected)
    #expect(!before.rejected)

    #expect(scheduler.lastSyncedAt == before.lastSyncedAt)
    #expect(scheduler.lastOutcome == before.outcome)
    #expect(!scheduler.hasRejectedChanges, "옛 서버가 거절한 변경을 새 연결의 알림으로 올리지 않는다")
  }

  @Test func anOfflineResultFromBeforeTheChangeChangesNothing() async {
    let (scheduler, before) = await schedulerAfterAStaleRun(first: .synced, stale: .offline)

    #expect(scheduler.lastOutcome == before.outcome, "옛 연결의 오프라인이 새 연결의 결과를 덮지 않는다")
    #expect(scheduler.lastSyncedAt == before.lastSyncedAt)
    #expect(scheduler.hasRejectedChanges == before.rejected)
  }

  @Test func aRunStartedAfterTheChangeIsJudgedByTheNewConnection() async {
    let connection = FakeSyncConnection()
    connection.holdsRuns = true
    connection.attempts = [.finished(.synced), .finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()

    // 도는 실행이 끝나기 전에 연결이 바뀌었고, 그 뒤에 시작하는 실행은 새 세대로 시작한다.
    scheduler.connectionDidChange()
    await settle()
    connection.releaseHeldRun()
    await settle()
    connection.releaseHeldRun()
    await settle()

    #expect(connection.runCount == 2)
    #expect(scheduler.keyRejected, "새 연결의 실행이 받은 401은 새 키의 거절이다")
  }

  @Test func connectionWasVerifiedClearsTheRejectionAndSyncs() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()
    #expect(scheduler.keyRejected)

    scheduler.connectionWasVerified(startedIn: scheduler.sessionGeneration)
    #expect(!scheduler.keyRejected)
    await settle()

    #expect(connection.runCount == 2)
    #expect(scheduler.lastOutcome == .synced)
  }

  @Test func aVerificationFromBeforeTheChangeIsIgnored() async {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized), .finished(.unauthorized)]
    let scheduler = makeScheduler(connection, clock: ManualClock())
    scheduler.appBecameActive()
    await settle()
    let startedIn = scheduler.sessionGeneration

    // 확인하는 사이 키가 바뀌고, 바뀐 키도 거절됐다. 옛 키의 `.ok`가 늦게 도착해도 바뀐 키의 거절을 풀지 않는다.
    scheduler.connectionDidChange()
    await settle()
    #expect(scheduler.keyRejected)
    let runs = connection.runCount
    scheduler.connectionWasVerified(startedIn: startedIn)
    await settle()

    #expect(scheduler.keyRejected)
    #expect(connection.runCount == runs)
  }

  @Test func eachConnectionChangeStartsANewSession() async {
    let scheduler = makeScheduler(FakeSyncConnection(), clock: ManualClock())
    let start = scheduler.sessionGeneration

    scheduler.connectionDidChange()
    let afterFirst = scheduler.sessionGeneration
    #expect(afterFirst != start)

    scheduler.connectionDidChange()
    #expect(scheduler.sessionGeneration != afterFirst)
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
    #expect(scheduler.keyRejected)
    #expect(scheduler.hasRejectedChanges, "401도 알림을 지우지 않는다")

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
    // 엔진이 돌지 않은 skipped만 빼고 모두 알린다: synced, offline, unauthorized(키 거절), pushRejected.
    #expect(heard.value == 4)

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

  @Test func environmentConnectionSkipsWithoutServerOrKey() async throws {
    let environment = try AppEnvironment(mode: .test)
    let connection = EnvironmentSyncConnection(environment)

    // 서버 주소가 없다: 앱은 로컬로만 쓴다.
    #expect(environment.serverURL == nil)
    guard case .skipped = await connection.run() else {
      Issue.record("서버 주소가 없으면 건너뛰어야 한다")
      return
    }

    // 서버 주소는 있지만 키가 없다: 401과 다르다.
    #expect(await environment.setServerURL(URL(string: "http://127.0.0.1:8080")))
    #expect(environment.serverURL == URL(string: "http://127.0.0.1:8080"))
    guard case .skipped = await connection.run() else {
      Issue.record("키가 없으면 건너뛰어야 한다")
      return
    }
  }

  @Test func theStartHookIsNotCalledWhenTheAttemptIsSkipped() async throws {
    let environment = try AppEnvironment(mode: .test)
    let started = Counter()
    let connection = EnvironmentSyncConnection(environment, onStart: { started.value += 1 })

    guard case .skipped = await connection.run() else {
      Issue.record("서버 주소가 없으면 건너뛰어야 한다")
      return
    }
    #expect(await environment.setServerURL(URL(string: "http://127.0.0.1:8080")))
    guard case .skipped = await connection.run() else {
      Issue.record("키가 없으면 건너뛰어야 한다")
      return
    }

    #expect(started.value == 0, "서버를 부르지 않은 시도는 시도 시각을 남기지 않는다")
  }

  @Test func theStartHookIsCalledOnceBeforeTheServerAnswers() async throws {
    // 서버가 응답하기 전(pull이 멈춰 있는 동안)에 이미 알렸어야 한다: 끝난 뒤에만 남기면 그 사이가 비어 위젯이 같은 서버를 또 부른다.
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey, holdsPull: true)
    let environment = try AppEnvironment(mode: .test, transport: transport, keyStore: InMemoryAPIKeyStore(fakeAPIKey))
    #expect(await environment.setServerURL(URL(string: "http://127.0.0.1:8080")))
    let started = Counter()
    let connection = EnvironmentSyncConnection(environment, onStart: { started.value += 1 })

    let run = Task { await connection.run() }
    #expect(await waitUntil { await transport.pullIsHeld })

    #expect(started.value == 1)
    await transport.releasePull()
    guard case .finished(let outcome) = await run.value else {
      Issue.record("키가 있으면 서버와 맞춰야 한다")
      return
    }
    #expect(outcome == .synced)
    #expect(started.value == 1)
  }

  @Test func aWrongKeyIsRejectedAndTheRightKeyClearsIt() async throws {
    // 진짜 엔진과 가짜 서버: 서버는 `fakeAPIKey`만 받아들이고 앱에는 다른 키가 들어 있다.
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)
    let environment = try AppEnvironment(
      mode: .test, transport: transport, keyStore: InMemoryAPIKeyStore(otherFakeAPIKey))
    #expect(await environment.setServerURL(URL(string: "http://127.0.0.1:8080")))
    let scheduler = SyncScheduler(connection: EnvironmentSyncConnection(environment))

    scheduler.syncNow()
    #expect(await waitUntil { scheduler.finishedRuns == 1 && !scheduler.isSyncing })
    #expect(scheduler.keyRejected)
    #expect(scheduler.lastOutcome == .unauthorized)

    // 사용자가 맞는 키를 저장했다.
    #expect(await environment.setAPIKey(fakeAPIKey))
    scheduler.connectionDidChange()
    #expect(await waitUntil { scheduler.finishedRuns == 2 && !scheduler.isSyncing })

    #expect(!scheduler.keyRejected)
    #expect(scheduler.lastOutcome == .synced)
  }
}
