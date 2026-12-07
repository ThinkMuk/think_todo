import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 위젯 동기화 가드의 규칙과 기록. 버리는 설정 묶음만 쓴다(앱 그룹 설정에 닿지 않는다).
@Suite struct SyncGateTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)

  /// 테스트마다 따로 쓰고 버리는 설정 묶음.
  private func makeDefaults() -> UserDefaults {
    let name = "SyncGateTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    return defaults
  }

  // MARK: - 규칙

  @Test func theMinimumIntervalIsFifteenMinutes() {
    #expect(SyncGate.minimumInterval == 15 * 60)
  }

  @Test func syncsWhenThereIsNoLastAttempt() {
    #expect(SyncGate.shouldSync(now: now, last: nil))
  }

  @Test func doesNotSyncInsideTheInterval() {
    #expect(!SyncGate.shouldSync(now: now, last: now))
    #expect(!SyncGate.shouldSync(now: now, last: now.addingTimeInterval(-14 * 60 - 59)))
  }

  @Test func syncsExactlyAtAndAfterTheInterval() {
    #expect(SyncGate.shouldSync(now: now, last: now.addingTimeInterval(-15 * 60)), "경계는 포함한다")
    #expect(SyncGate.shouldSync(now: now, last: now.addingTimeInterval(-3 * 60 * 60)))
  }

  @Test func syncsWhenTheLastAttemptIsInTheFuture() {
    // 시계를 되돌렸거나 다른 기기의 시각이 들어온 경우: 영영 막히지 않게 한다.
    #expect(SyncGate.shouldSync(now: now, last: now.addingTimeInterval(1)))
    #expect(SyncGate.shouldSync(now: now, last: now.addingTimeInterval(24 * 60 * 60)))
  }

  @Test func theIntervalIsAParameter() {
    #expect(SyncGate.shouldSync(now: now, last: now.addingTimeInterval(-60), minimumInterval: 60))
    #expect(!SyncGate.shouldSync(now: now, last: now.addingTimeInterval(-59), minimumInterval: 60))
  }

  // MARK: - 방금 조작

  @Test func theInteractionWindowIsFiveSecondsAndTheRetryIsNinetySeconds() {
    #expect(SyncGate.interactionWindow == 5)
    #expect(SyncGate.interactionRetryInterval == 90)
  }

  @Test func anInteractionInsideTheWindowIsRecent() {
    #expect(SyncGate.isRecentInteraction(now: now, last: now), "방금 눌렀다")
    #expect(SyncGate.isRecentInteraction(now: now, last: now.addingTimeInterval(-4.9)))
    #expect(SyncGate.isRecentInteraction(now: now, last: now.addingTimeInterval(-5)), "경계는 포함한다")
  }

  @Test func anInteractionOutsideTheWindowIsNotRecent() {
    #expect(!SyncGate.isRecentInteraction(now: now, last: now.addingTimeInterval(-5.1)))
    #expect(!SyncGate.isRecentInteraction(now: now, last: now.addingTimeInterval(-60)))
    #expect(!SyncGate.isRecentInteraction(now: now, last: nil), "조작한 적이 없다")
  }

  @Test func anInteractionInTheFutureIsInvalid() {
    // 시계를 되돌렸거나 다른 기기의 시각이 들어온 경우: 동기화가 영영 막히지 않게 한다.
    #expect(!SyncGate.isRecentInteraction(now: now, last: now.addingTimeInterval(1)))
    #expect(!SyncGate.isRecentInteraction(now: now, last: now.addingTimeInterval(24 * 60 * 60)))
  }

  @Test func theWindowIsAParameter() {
    #expect(SyncGate.isRecentInteraction(now: now, last: now.addingTimeInterval(-30), window: 30))
    #expect(!SyncGate.isRecentInteraction(now: now, last: now.addingTimeInterval(-31), window: 30))
  }

  @Test func aRecentInteractionComesBeforeTheIntervalGate() {
    // 가드가 닫힌 까닭이 다른 타임라인의 진행 중인 동기화일 수 있어서, 조작 직후의 타임라인은 늘 짧게 다시 만들어야 한다.
    let recent = now.addingTimeInterval(-2)
    #expect(SyncGate.decide(now: now, lastAttempt: nil, lastInteraction: recent) == .recentInteraction)
    #expect(SyncGate.decide(now: now, lastAttempt: now.addingTimeInterval(-60), lastInteraction: recent) == .recentInteraction)
  }

  @Test func withoutARecentInteractionTheIntervalGateDecides() {
    let old = now.addingTimeInterval(-30)
    #expect(SyncGate.decide(now: now, lastAttempt: nil, lastInteraction: nil) == .proceed)
    #expect(SyncGate.decide(now: now, lastAttempt: nil, lastInteraction: old) == .proceed)
    #expect(SyncGate.decide(now: now, lastAttempt: now.addingTimeInterval(-60), lastInteraction: old) == .tooSoon)
    #expect(SyncGate.decide(now: now, lastAttempt: now.addingTimeInterval(-15 * 60), lastInteraction: old) == .proceed)
    #expect(
      SyncGate.decide(now: now, lastAttempt: nil, lastInteraction: now.addingTimeInterval(60)) == .proceed,
      "미래의 조작 시각은 무시한다")
  }

  @Test func theRefreshIntervalIsNinetySecondsOnlyAfterSkippingForAnInteraction() {
    #expect(SyncGate.refreshInterval(after: .skippedRecentInteraction) == 90)
    #expect(SyncGate.refreshInterval(after: nil) == 15 * 60, "가드에 막혀 건너뛴 경우")
    for result: SyncGate.Result in [.synced, .offline, .unauthorized, .pushRejected, .noKey, .noServer, .timeout] {
      #expect(SyncGate.refreshInterval(after: result) == 15 * 60, "\(result)")
    }
  }

  @Test func recordingAnInteractionStoresItAndNothingElse() {
    let defaults = makeDefaults()
    #expect(SyncGate.lastInteraction(in: defaults) == nil)

    SyncGate.recordInteraction(at: now, in: defaults)

    #expect(SyncGate.lastInteraction(in: defaults) == now)
    #expect(SyncGate.lastAttempt(in: defaults) == nil)
    #expect(SyncGate.lastResult(in: defaults) == nil)
  }

  // MARK: - 기록

  @Test func claimingRecordsTheAttemptTimeAndAClosedGateBlocksTheNext() {
    let defaults = makeDefaults()

    #expect(SyncGate.claim(now: now, in: defaults) == .proceed)
    #expect(SyncGate.lastAttempt(in: defaults) == now)

    #expect(SyncGate.claim(now: now.addingTimeInterval(60), in: defaults) == .tooSoon)
    #expect(SyncGate.lastAttempt(in: defaults) == now, "막힌 시도는 시각을 덮지 않는다")

    #expect(SyncGate.claim(now: now.addingTimeInterval(15 * 60), in: defaults) == .proceed)
    #expect(SyncGate.lastAttempt(in: defaults) == now.addingTimeInterval(15 * 60))
  }

  @Test func claimingRightAfterAnInteractionSkipsWithoutRecordingTheAttemptTime() {
    let defaults = makeDefaults()
    SyncGate.recordInteraction(at: now.addingTimeInterval(-2), in: defaults)

    #expect(SyncGate.claim(now: now, in: defaults) == .recentInteraction)
    #expect(SyncGate.lastAttempt(in: defaults) == nil, "건너뛴 것은 시도가 아니다: 시각을 남기면 15분 동안 막힌다")
    #expect(SyncGate.lastResult(in: defaults) == nil)
  }

  @Test func claimingRightAfterAnInteractionKeepsAnEarlierAttemptTime() {
    let defaults = makeDefaults()
    let earlier = now.addingTimeInterval(-60)
    defaults.set(earlier, forKey: SyncGate.lastAttemptKey)
    SyncGate.recordInteraction(at: now.addingTimeInterval(-1), in: defaults)

    #expect(SyncGate.claim(now: now, in: defaults) == .recentInteraction)
    #expect(SyncGate.lastAttempt(in: defaults) == earlier)
  }

  @Test func claimingAfterTheWindowGoesAheadAgain() {
    let defaults = makeDefaults()
    SyncGate.recordInteraction(at: now, in: defaults)

    #expect(SyncGate.claim(now: now.addingTimeInterval(6), in: defaults) == .proceed)
    #expect(SyncGate.lastAttempt(in: defaults) == now.addingTimeInterval(6))
  }

  @Test func theAppRecordingTheStartSetsOnlyTheAttemptTimeAndClosesTheGate() {
    let defaults = makeDefaults()

    SyncGate.recordStart(at: now, in: defaults)

    #expect(SyncGate.lastAttempt(in: defaults) == now)
    #expect(SyncGate.lastResult(in: defaults) == nil, "끝나기 전이라 결과는 없다")
    #expect(
      SyncGate.claim(now: now.addingTimeInterval(60), in: defaults) == .tooSoon, "앱이 서버를 부르기 시작했으면 위젯은 건너뛴다")
  }

  @Test func onlyOneOfManyConcurrentClaimsPasses() async {
    // `UserDefaults`는 스레드 안전하다. 여러 작업이 같은 설정 묶음을 두고 겨루게 하려고 검사를 끈다.
    nonisolated(unsafe) let defaults = makeDefaults()
    let now = now

    let passed = await withTaskGroup(of: Bool.self) { group in
      for _ in 0..<50 {
        group.addTask { SyncGate.claim(now: now, in: defaults) == .proceed }
      }
      return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
    }

    #expect(passed == 1, "위젯 여러 개가 동시에 와도 하나만 서버를 부른다")
  }

  @Test func recordingAResultKeepsTheLastOne() {
    let defaults = makeDefaults()
    #expect(SyncGate.lastResult(in: defaults) == nil)

    SyncGate.record(.offline, in: defaults)
    #expect(SyncGate.lastResult(in: defaults) == .offline)
    SyncGate.record(.timeout, in: defaults)
    #expect(SyncGate.lastResult(in: defaults) == .timeout)
  }

  @Test func theAppRecordingASyncSetsTheTimeAndTheResultTogether() {
    let defaults = makeDefaults()

    SyncGate.recordSuccess(.synced, at: now, in: defaults)

    #expect(SyncGate.lastAttempt(in: defaults) == now)
    #expect(SyncGate.lastResult(in: defaults) == .synced)
    #expect(SyncGate.claim(now: now.addingTimeInterval(60), in: defaults) == .tooSoon, "앱이 방금 맞췄으면 위젯은 건너뛴다")
  }

  @Test func everyEngineOutcomeMapsToItsResult() {
    #expect(SyncGate.result(for: .synced) == .synced)
    #expect(SyncGate.result(for: .offline) == .offline)
    #expect(SyncGate.result(for: .unauthorized) == .unauthorized)
    #expect(SyncGate.result(for: .pushRejected) == .pushRejected)
  }

  @Test func resultsAreStoredAsReadableNames() {
    let all: [SyncGate.Result] = [
      .synced, .offline, .unauthorized, .pushRejected, .noKey, .noServer, .timeout, .skippedRecentInteraction,
    ]

    #expect(
      all.map(\.rawValue) == [
        "synced", "offline", "unauthorized", "pushRejected", "noKey", "noServer", "timeout", "skippedRecentInteraction",
      ])
  }

  // MARK: - 서버 주소

  @MainActor
  @Test func theServerURLKeyIsTheOneTheAppWrites() {
    // 위젯은 `AppEnvironment`를 컴파일하지 않아 키 글자를 따로 둔다. 앱이 쓰는 키와 같아야 위젯이 주소를 읽는다.
    #expect(SyncGate.serverURLKey == AppEnvironment.serverURLKey)
  }

  @Test func readsAUsableServerURLAndNothingElse() {
    let defaults = makeDefaults()
    #expect(SyncGate.serverURL(in: defaults) == nil, "저장한 적이 없다")

    defaults.set("http://127.0.0.1:8080", forKey: SyncGate.serverURLKey)
    #expect(SyncGate.serverURL(in: defaults)?.absoluteString == "http://127.0.0.1:8080")

    defaults.set("https://todo.example.com", forKey: SyncGate.serverURLKey)
    #expect(SyncGate.serverURL(in: defaults)?.host() == "todo.example.com")

    for unusable in ["", "   ", "ftp://todo.example.com", "todo.example.com", "http://", "file:///tmp/x"] {
      defaults.set(unusable, forKey: SyncGate.serverURLKey)
      #expect(SyncGate.serverURL(in: defaults) == nil, "\(unusable)")
    }
  }
}
