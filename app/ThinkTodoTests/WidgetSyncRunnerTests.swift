import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 가짜 키 보관소와 가짜 전송, 메모리 저장소로 위젯 동기화의 순서와 마감을 본다. 네트워크도 키체인도 쓰지 않는다.
@Suite struct WidgetSyncRunnerTests {
  private let now = Date(timeIntervalSince1970: 1_800_000_000)
  private let serverURL = "http://127.0.0.1:8080"

  private func makeDefaults(serverURL: String? = nil) -> UserDefaults {
    let name = "WidgetSyncRunnerTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defaults.removePersistentDomain(forName: name)
    if let serverURL { defaults.set(serverURL, forKey: SyncGate.serverURLKey) }
    return defaults
  }

  private func run(
    defaults: UserDefaults, key: String? = fakeAPIKey, transport: any HTTPTransport, timeout: TimeInterval = 10
  ) async -> SyncGate.Result? {
    await WidgetSyncRunner.run(
      store: InMemoryStore(), now: now, defaults: defaults, keyStore: InMemoryAPIKeyStore(key), transport: transport,
      timeout: timeout)
  }

  // MARK: - 하지 않는 경우

  @Test func withoutAServerURLItRecordsNoServerAndSendsNothing() async {
    let defaults = makeDefaults()
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)

    let result = await run(defaults: defaults, transport: transport)

    #expect(result == .noServer)
    #expect(SyncGate.lastResult(in: defaults) == .noServer)
    #expect(SyncGate.lastAttempt(in: defaults) == nil, "네트워크를 부르지 않았으니 시도 시각은 남기지 않는다")
    #expect(await transport.syncRequestCount == 0)
  }

  @Test func withoutAKeyItRecordsNoKeyAndSendsNothing() async {
    let defaults = makeDefaults(serverURL: serverURL)
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)

    for key in [nil, "", "   "] as [String?] {
      let result = await run(defaults: defaults, key: key, transport: transport)

      #expect(result == .noKey, "\(String(describing: key))")
    }
    #expect(SyncGate.lastResult(in: defaults) == .noKey)
    #expect(SyncGate.lastAttempt(in: defaults) == nil)
    #expect(await transport.syncRequestCount == 0)
  }

  @Test func insideTheIntervalItSkipsWithoutTouchingTheRecordOrTheNetwork() async {
    let defaults = makeDefaults(serverURL: serverURL)
    let last = now.addingTimeInterval(-60)
    defaults.set(last, forKey: SyncGate.lastAttemptKey)
    SyncGate.record(.offline, in: defaults)
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)

    let result = await run(defaults: defaults, transport: transport)

    #expect(result == nil)
    #expect(SyncGate.lastAttempt(in: defaults) == last)
    #expect(SyncGate.lastResult(in: defaults) == .offline)
    #expect(await transport.syncRequestCount == 0)
  }

  // MARK: - 방금 조작

  @Test func rightAfterAnInteractionItSkipsAndRecordsNothing() async {
    let defaults = makeDefaults(serverURL: serverURL)
    SyncGate.recordInteraction(at: now.addingTimeInterval(-2), in: defaults)
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)

    let result = await run(defaults: defaults, transport: transport)

    #expect(result == .skippedRecentInteraction)
    #expect(SyncGate.lastAttempt(in: defaults) == nil, "시도 시각을 남기면 15분 동안 막힌다")
    #expect(SyncGate.lastResult(in: defaults) == nil, "건너뛴 것은 마지막 결과를 덮지 않는다")
    #expect(await transport.syncRequestCount == 0)
  }

  @Test func anInteractionBeatsAClosedGate() async {
    // 가드가 닫힌 까닭이 다른 타임라인의 진행 중인 동기화일 수 있다. 조작 직후의 타임라인은 짧게 다시 만들게 해야 한다.
    let defaults = makeDefaults(serverURL: serverURL)
    let last = now.addingTimeInterval(-60)
    defaults.set(last, forKey: SyncGate.lastAttemptKey)
    SyncGate.recordInteraction(at: now.addingTimeInterval(-1), in: defaults)

    let result = await run(defaults: defaults, transport: ScriptedTransport(acceptedKey: fakeAPIKey))

    #expect(result == .skippedRecentInteraction)
    #expect(SyncGate.lastAttempt(in: defaults) == last)
  }

  @Test func anInteractionOutsideTheWindowSyncsAsUsual() async {
    let defaults = makeDefaults(serverURL: serverURL)
    SyncGate.recordInteraction(at: now.addingTimeInterval(-6), in: defaults)

    let result = await run(defaults: defaults, transport: ScriptedTransport(acceptedKey: fakeAPIKey))

    #expect(result == .synced)
    #expect(SyncGate.lastAttempt(in: defaults) == now)
  }

  // MARK: - 하는 경우

  @Test func whenDueItSyncsAndRecordsTheTimeAndTheResult() async {
    let defaults = makeDefaults(serverURL: serverURL)
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)

    let result = await run(defaults: defaults, transport: transport)

    #expect(result == .synced)
    #expect(SyncGate.lastAttempt(in: defaults) == now)
    #expect(SyncGate.lastResult(in: defaults) == .synced)
    #expect(await transport.syncRequestCount >= 1)
    #expect(await transport.syncRequests.allSatisfy { $0.host == "127.0.0.1" }, "앱이 저장한 서버 주소로만 나간다")
    #expect(await transport.syncAuthorizations.allSatisfy { $0 == "Bearer \(fakeAPIKey)" })
  }

  @Test func aRejectedKeyIsRecordedAsUnauthorized() async {
    let defaults = makeDefaults(serverURL: serverURL)
    let transport = ScriptedTransport(acceptedKey: otherFakeAPIKey)

    let result = await run(defaults: defaults, transport: transport)

    #expect(result == .unauthorized)
    #expect(SyncGate.lastResult(in: defaults) == .unauthorized)
    #expect(SyncGate.lastAttempt(in: defaults) == now, "거절돼도 시도다: 15분 안에 같은 키로 다시 부르지 않는다")
  }

  @Test func aNetworkFailureIsOfflineNotTimeout() async {
    let defaults = makeDefaults(serverURL: serverURL)

    let result = await run(defaults: defaults, transport: FailingTransport())

    #expect(result == .offline)
    #expect(SyncGate.lastResult(in: defaults) == .offline)
    #expect(SyncGate.lastAttempt(in: defaults) == now)
  }

  @Test func theAttemptTimeIsRecordedBeforeTheFirstRequestGoesOut() async {
    let defaults = makeDefaults(serverURL: serverURL)
    let spy = AttemptSpyTransport(defaults: UserDefaultsBox(defaults))

    _ = await run(defaults: defaults, transport: spy)

    #expect(await spy.attemptSeenAtFirstSend == now, "먼저 남겨야 뒤에 오는 위젯과 인텐트가 같은 시각을 보고 건너뛴다")
  }

  @Test func theSecondCallInsideTheIntervalSendsNothingMore() async {
    let defaults = makeDefaults(serverURL: serverURL)
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)

    _ = await run(defaults: defaults, transport: transport)
    let afterFirst = await transport.syncRequestCount
    let second = await run(defaults: defaults, transport: transport)

    #expect(second == nil)
    #expect(await transport.syncRequestCount == afterFirst)
  }

  // MARK: - 마감

  @Test func aHungServerEndsAtTheDeadlineAsTimeoutAndTheRequestIsCancelled() async {
    let defaults = makeDefaults(serverURL: serverURL)
    let transport = HangingTransport()
    let started = ContinuousClock.now

    let result = await run(defaults: defaults, transport: transport, timeout: 0.3)

    let elapsed = ContinuousClock.now - started
    #expect(result == .timeout)
    #expect(SyncGate.lastResult(in: defaults) == .timeout)
    #expect(SyncGate.lastAttempt(in: defaults) == now)
    #expect(elapsed < .seconds(5), "마감 뒤에 끝난다(서버를 60초 기다리지 않는다)")
    #expect(await transport.cancelledCount == 1, "진행 중이던 요청은 끊긴다")
  }

  @Test func afterTheDeadlineNoFurtherRequestIsSentAndTheEngineIsDone() async throws {
    let defaults = makeDefaults(serverURL: serverURL)
    let transport = HangingTransport()

    _ = await run(defaults: defaults, transport: transport, timeout: 0.2)
    // 엔진이 뒤에 남아 계속 도는지 본다: 돌려받은 뒤에도 새 요청이 나가면 안 된다.
    try await Task.sleep(for: .milliseconds(400))

    #expect(await transport.sendCount == 1)
  }

  // MARK: - 여러 위젯이 함께 부를 때

  private func runShared(
    defaults: UserDefaults, inFlight: SyncInFlight, transport: any HTTPTransport
  ) async -> SyncGate.Result? {
    await WidgetSyncRunner.runShared(
      store: InMemoryStore(), now: now, defaults: defaults, keyStore: InMemoryAPIKeyStore(fakeAPIKey),
      transport: transport, inFlight: inFlight)
  }

  @Test func aTimelineThatArrivesDuringASyncWaitsForItAndSharesItsResult() async {
    let defaults = makeDefaults(serverURL: serverURL)
    let inFlight = SyncInFlight()
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey, holdsPull: true)
    nonisolated(unsafe) let sharedDefaults = defaults
    let now = now

    // 동기화 하나가 서버에 보내는 요청 수(합류하지 않으면 이 수가 둘로 는다).
    let baselineTransport = ScriptedTransport(acceptedKey: fakeAPIKey)
    _ = await run(defaults: makeDefaults(serverURL: serverURL), transport: baselineTransport)
    let oneSyncRequests = await baselineTransport.syncRequestCount

    async let first = WidgetSyncRunner.runShared(
      store: InMemoryStore(), now: now, defaults: sharedDefaults, keyStore: InMemoryAPIKeyStore(fakeAPIKey),
      transport: transport, inFlight: inFlight)
    #expect(await waitUntil { await transport.pullIsHeld }, "첫 동기화가 서버 응답에서 멈췄다")

    async let second = WidgetSyncRunner.runShared(
      store: InMemoryStore(), now: now, defaults: sharedDefaults, keyStore: InMemoryAPIKeyStore(fakeAPIKey),
      transport: transport, inFlight: inFlight)
    #expect(await waitUntil { await inFlight.waitingCount == 1 }, "두 번째 타임라인이 끝나기를 기다린다")

    await transport.releasePull()
    let (firstResult, secondResult) = await (first, second)

    #expect(firstResult == .synced)
    #expect(secondResult == .synced, "기다린 쪽도 같은 결과를 받는다(뒤이어 읽을 때 방금 맞춘 변경이 보인다)")
    #expect(await transport.syncRequestCount == oneSyncRequests, "서버는 한 번만 부른다")
    #expect(await inFlight.waitingCount == 0)
  }

  @Test func whenNothingIsInProgressAGuardBlockedTimelineReturnsAtOnce() async {
    let defaults = makeDefaults(serverURL: serverURL)
    defaults.set(now.addingTimeInterval(-60), forKey: SyncGate.lastAttemptKey)
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)

    let result = await runShared(defaults: defaults, inFlight: SyncInFlight(), transport: transport)

    #expect(result == nil, "기다리지 않고 곧바로 읽는다")
    #expect(await transport.syncRequestCount == 0)
  }

  @Test func theInProgressMarkIsClearedSoALaterTimelineStartsItsOwnSync() async {
    let defaults = makeDefaults(serverURL: serverURL)
    let inFlight = SyncInFlight()
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)

    let first = await runShared(defaults: defaults, inFlight: inFlight, transport: transport)
    defaults.removeObject(forKey: SyncGate.lastAttemptKey)
    let second = await runShared(defaults: defaults, inFlight: inFlight, transport: transport)

    #expect(first == .synced)
    #expect(second == .synced, "끝난 동기화에는 합류하지 않는다")
  }

  @Test func aTimelineRightAfterAnInteractionNeitherStartsNorJoinsASync() async {
    let defaults = makeDefaults(serverURL: serverURL)
    SyncGate.recordInteraction(at: now.addingTimeInterval(-1), in: defaults)
    let inFlight = SyncInFlight()
    #expect(await inFlight.enter() == .starter, "진행 중인 동기화가 있다(끝나지 않는다)")
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)

    let result = await runShared(defaults: defaults, inFlight: inFlight, transport: transport)

    #expect(result == .skippedRecentInteraction, "합류해서 기다리면 눌린 결과가 최대 10초 늦게 보인다")
    #expect(await inFlight.waitingCount == 0)
    #expect(await transport.syncRequestCount == 0)
  }

  @Test func theInProgressMarkTracksOneStarterAndItsWaiters() async {
    let inFlight = SyncInFlight()
    #expect(await inFlight.enter() == .starter)

    async let waiter = inFlight.enter()
    #expect(await waitUntil { await inFlight.waitingCount == 1 })
    await inFlight.finish(.offline)

    #expect(await waiter == .joined(.offline))
    #expect(await inFlight.enter() == .starter, "끝나면 다음 호출이 새 시작자가 된다")
  }

  @Test func waitersGetTheStartersEmptyResultToo() async {
    let inFlight = SyncInFlight()
    _ = await inFlight.enter()

    async let waiter = inFlight.enter()
    #expect(await waitUntil { await inFlight.waitingCount == 1 })
    await inFlight.finish(nil)

    #expect(await waiter == .joined(nil))
  }

  // MARK: - 마감 감싸개

  @Test func theDeadlineTransportPassesAResponseThroughWithinTheTime() async throws {
    let inner = ScriptedTransport(acceptedKey: fakeAPIKey)
    let deadline = DeadlineTransport(wrapping: inner, timeout: 5)
    var request = URLRequest(url: URL(string: "http://127.0.0.1:8080/api/v1/health")!)
    request.httpMethod = "GET"

    let (data, response) = try await deadline.send(request)

    #expect(response.statusCode == 200)
    #expect(!data.isEmpty)
    #expect(!deadline.didExpire)
  }

  @Test func theDeadlineTransportRefusesToSendOncePastTheDeadline() async throws {
    let inner = HangingTransport()
    let deadline = DeadlineTransport(wrapping: inner, timeout: 0)
    let request = URLRequest(url: URL(string: "http://127.0.0.1:8080/api/v1/health")!)

    await #expect(throws: URLError.self) { try await deadline.send(request) }

    #expect(deadline.didExpire)
    #expect(await inner.sendCount == 0, "마감이 지났으면 요청을 아예 보내지 않는다")
  }

  @Test func aTransportFailureThatIsNotTheDeadlineDoesNotMarkExpiry() async {
    let deadline = DeadlineTransport(wrapping: FailingTransport(), timeout: 5)
    let request = URLRequest(url: URL(string: "http://127.0.0.1:8080/api/v1/health")!)

    await #expect(throws: URLError.self) { try await deadline.send(request) }

    #expect(!deadline.didExpire)
  }
}

// MARK: - 가짜 전송

/// 늘 연결 실패로 끝나는 전송.
private struct FailingTransport: HTTPTransport {
  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    throw URLError(.notConnectedToInternet)
  }
}

/// 응답하지 않는 서버. 취소되면 깨어나 센다(구조적 취소가 요청까지 닿는지 보려는 용도).
private actor HangingTransport: HTTPTransport {
  private(set) var sendCount = 0
  private(set) var cancelledCount = 0

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    sendCount += 1
    do {
      try await Task.sleep(for: .seconds(60))
    } catch {
      cancelledCount += 1
      throw error
    }
    throw URLError(.timedOut)
  }
}

/// 첫 요청이 나갈 때 `lastAttempt` 기록을 읽어 둔 뒤 연결 실패로 끝난다.
private actor AttemptSpyTransport: HTTPTransport {
  private let defaults: UserDefaultsBox
  private(set) var attemptSeenAtFirstSend: Date?
  private var seen = false

  init(defaults: UserDefaultsBox) { self.defaults = defaults }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    if !seen {
      seen = true
      attemptSeenAtFirstSend = SyncGate.lastAttempt(in: defaults.value)
    }
    throw URLError(.notConnectedToInternet)
  }
}

/// `UserDefaults`는 스레드 안전해서 액터 사이로 넘겨도 된다(테스트 전용 포장).
private struct UserDefaultsBox: @unchecked Sendable {
  let value: UserDefaults
  init(_ value: UserDefaults) { self.value = value }
}
