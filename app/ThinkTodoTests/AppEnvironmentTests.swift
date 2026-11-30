import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 테스트가 쓰는 가짜 키. 진짜 키가 아니다. 실제 키체인은 어떤 테스트도 건드리지 않는다(`InMemoryAPIKeyStore`만 쓴다).
let fakeAPIKey = "test-key-not-a-real-secret"
let otherFakeAPIKey = "second-fake-key-not-a-real-secret"

/// 서버를 흉내 내는 전송: `health`는 키 없이 200이고, `sync/pull`과 `sync/push`는 `Authorization`이
/// `Bearer <받아들이는 키>`와 같을 때만 200, 아니면 401이다. pull 응답은 붙들어 둘 수 있다(`holdsPull`, `releasePull()`로 보낸다).
/// pull 응답의 `nextSeq`는 `pullNextSeq`다(받은 위치가 움직였는지 보려는 용도).
/// `health` 응답도 붙들어 둘 수 있다(`holdsHealth`, `releaseHealth()`: 연결 확인이 도는 사이 키가 바뀌는 것을 만들려는 용도).
/// push 응답도 붙들어 둘 수 있다(`holdsPush`, `releasePush()`: 올리는 도중에 연결이 바뀌는 것을 만들려는 용도).
actor ScriptedTransport: HTTPTransport {
  /// push나 pull 요청 하나가 어느 호스트로 어떤 `Authorization`을 달고 나갔는지.
  struct SyncRequest: Equatable, Sendable {
    let path: String
    let host: String?
    let authorization: String?
  }

  private let acceptedKey: String?
  private let pullNextSeq: Int
  private let holdsPull: Bool
  private let holdsPush: Bool
  private let holdsHealth: Bool
  private(set) var paths: [String] = []
  /// push와 pull 요청(보낸 순서).
  private(set) var syncRequests: [SyncRequest] = []
  private var heldPull: CheckedContinuation<Void, Never>?
  private var heldPush: CheckedContinuation<Void, Never>?
  private var heldHealth: CheckedContinuation<Void, Never>?

  init(
    acceptedKey: String?, pullNextSeq: Int = 0, holdsPull: Bool = false, holdsHealth: Bool = false,
    holdsPush: Bool = false
  ) {
    self.acceptedKey = acceptedKey
    self.pullNextSeq = pullNextSeq
    self.holdsPull = holdsPull
    self.holdsPush = holdsPush
    self.holdsHealth = holdsHealth
  }

  var pullIsHeld: Bool { heldPull != nil }
  var pushIsHeld: Bool { heldPush != nil }
  var healthIsHeld: Bool { heldHealth != nil }
  var syncRequestCount: Int { syncRequests.count }
  /// push와 pull 요청마다의 `Authorization` 헤더(보낸 순서).
  var syncAuthorizations: [String?] { syncRequests.map(\.authorization) }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    guard let url = request.url else { throw URLError(.badURL) }
    paths.append(url.path)
    switch url.path {
    case "/api/v1/health":
      if holdsHealth { await withCheckedContinuation { heldHealth = $0 } }
      return (Data(#"{"status":"UP"}"#.utf8), Self.response(url, status: 200))
    case "/api/v1/sync/pull", "/api/v1/sync/push":
      let isPull = url.path.hasSuffix("/pull")
      let authorization = request.value(forHTTPHeaderField: "Authorization")
      syncRequests.append(SyncRequest(path: url.path, host: url.host(percentEncoded: false), authorization: authorization))
      if isPull, holdsPull { await withCheckedContinuation { heldPull = $0 } }
      if !isPull, holdsPush { await withCheckedContinuation { heldPush = $0 } }
      guard let acceptedKey, authorization == "Bearer \(acceptedKey)" else {
        return (Data(), Self.response(url, status: 401))
      }
      let body =
        isPull
        ? #"{"changes":{"categories":[],"todos":[],"routines":[],"routineSkips":[]},"nextSeq":\#(pullNextSeq),"hasMore":false}"#
        : #"{"results":[],"rejected":[],"serverSeq":0}"#
      return (Data(body.utf8), Self.response(url, status: 200))
    default:
      return (Data(), Self.response(url, status: 404))
    }
  }

  func releasePull() {
    heldPull?.resume()
    heldPull = nil
  }

  func releasePush() {
    heldPush?.resume()
    heldPush = nil
  }

  func releaseHealth() {
    heldHealth?.resume()
    heldHealth = nil
  }

  private static func response(_ url: URL, status: Int) -> HTTPURLResponse {
    HTTPURLResponse(
      url: url, statusCode: status, httpVersion: "HTTP/1.1",
      headerFields: ["Content-Type": "application/json; charset=utf-8"])!
  }
}

/// `save`가 불린 횟수를 센다.
actor CountingKeyStore: APIKeyStore {
  private var key: String?
  private(set) var saveCount = 0

  func load() async -> String? { key }

  func save(_ key: String?) async {
    saveCount += 1
    self.key = key
  }
}

/// `save`를 받고도 아무것도 저장하지 않는 키 보관소: 키체인 쓰기가 실패해 옛 값이 그대로 남는 것을 만들어 낸다.
actor DroppingKeyStore: APIKeyStore {
  private let key: String?
  private(set) var saveCount = 0

  init(_ key: String? = nil) {
    self.key = key
  }

  func load() async -> String? { key }

  func save(_ key: String?) async {
    saveCount += 1
  }
}

/// `save`를 붙들어 둘 수 있는 키 보관소: 키를 바꾸는 도중(저장하는 사이)에 다른 일이 끼어드는 것을 만들어 낸다.
actor HoldingKeyStore: APIKeyStore {
  private var key: String?
  private var holdsSave = false
  private var heldSave: CheckedContinuation<Void, Never>?

  init(_ key: String? = nil) {
    self.key = key
  }

  var saveIsHeld: Bool { heldSave != nil }

  func holdSaves() { holdsSave = true }

  func load() async -> String? { key }

  func save(_ key: String?) async {
    if holdsSave { await withCheckedContinuation { heldSave = $0 } }
    self.key = key
  }

  func releaseSave() {
    holdsSave = false
    heldSave?.resume()
    heldSave = nil
  }
}

/// 다른 액터에서 도는 일이 조건에 이를 때까지 기다린다(최대 2초).
@MainActor
func waitUntil(_ condition: @MainActor () async -> Bool) async -> Bool {
  for _ in 0..<200 {
    if await condition() { return true }
    try? await Task.sleep(for: .milliseconds(10))
  }
  return false
}

@MainActor
@Suite struct AppEnvironmentTests {
  private let oldServer = URL(string: "http://127.0.0.1:8080")!
  private let newServer = URL(string: "http://192.168.0.2:8080")!

  /// 키와 서버 주소가 있고, 서버에서 7번까지 받았고, 로컬에는 올리지 못한 할 일이 하나 있는 환경.
  private func makeSyncedEnvironment(
    key: String? = fakeAPIKey, transport: (any HTTPTransport)? = nil, keyStore: (any APIKeyStore)? = nil
  ) async throws -> (environment: AppEnvironment, todoID: UUID) {
    let environment = try AppEnvironment(
      mode: .test, transport: transport, keyStore: keyStore ?? InMemoryAPIKeyStore(key))
    await environment.ready()
    #expect(await environment.setServerURL(oldServer))
    let todo = try await environment.service.addTodo(
      title: "빨래", date: CalendarDate(year: 2026, month: 12, day: 1), categoryId: nil)
    try await environment.store.setLastPulledSeq(7)
    return (environment, todo.id)
  }

  private func expectLocalDataKept(_ environment: AppEnvironment, todoID: UUID) async throws {
    #expect(try await environment.store.fetchAll().todos.map(\.id) == [todoID])
    #expect(try await environment.store.pending(limit: 100).todos.map(\.id) == [todoID])
  }

  // MARK: - 키가 바뀔 때

  @Test func changingTheKeyResetsThePullPositionAndKeepsLocalData() async throws {
    let (environment, todoID) = try await makeSyncedEnvironment()

    #expect(await environment.setAPIKey(otherFakeAPIKey))

    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
    #expect(environment.hasAPIKey)
    #expect(environment.sync != nil, "새 키로 다시 조립된다")
  }

  @Test func savingTheSameKeyKeepsThePullPosition() async throws {
    let (environment, _) = try await makeSyncedEnvironment()
    let before = try #require(environment.sync)

    #expect(await environment.setAPIKey(fakeAPIKey) == false)
    // 붙여 넣을 때 따라온 공백과 줄바꿈은 키가 아니다.
    #expect(await environment.setAPIKey("  \(fakeAPIKey)\n") == false)

    #expect(try await environment.store.lastPulledSeq() == 7)
    #expect(environment.sync.map { $0 === before } == true, "바뀌지 않았으니 엔진도 그대로다")
  }

  @Test func addingAKeyResetsThePullPosition() async throws {
    let (environment, todoID) = try await makeSyncedEnvironment(key: nil)
    #expect(environment.sync == nil)

    #expect(await environment.setAPIKey(fakeAPIKey))

    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
    #expect(environment.sync != nil)
  }

  @Test func theKeyIsStoredInTheKeyStoreTrimmed() async throws {
    let keyStore = InMemoryAPIKeyStore()
    let environment = try AppEnvironment(mode: .test, keyStore: keyStore)

    #expect(await environment.setAPIKey("  \(fakeAPIKey)\n"))

    #expect(await keyStore.load() == fakeAPIKey)
  }

  // MARK: - 키가 없을 때

  @Test func withoutAKeyThereIsNoSync() async throws {
    // 서버 주소만 있다.
    let environment = try AppEnvironment(mode: .test)
    await environment.ready()
    #expect(await environment.setServerURL(oldServer))
    #expect(!environment.hasAPIKey)
    #expect(environment.sync == nil)
    guard case .skipped = await EnvironmentSyncConnection(environment).run() else {
      Issue.record("키가 없으면 건너뛰어야 한다(서버가 거절한 것과 다르다)")
      return
    }

    // 키만 있다.
    let keyOnly = try AppEnvironment(mode: .test, keyStore: InMemoryAPIKeyStore(fakeAPIKey))
    await keyOnly.ready()
    #expect(keyOnly.hasAPIKey)
    #expect(keyOnly.sync == nil)

    // 둘 다 있다.
    #expect(await keyOnly.setServerURL(oldServer))
    #expect(keyOnly.sync != nil)
  }

  @Test func clearingTheKeyStopsSync() async throws {
    let keyStore = InMemoryAPIKeyStore(fakeAPIKey)
    let (environment, todoID) = try await makeSyncedEnvironment(keyStore: keyStore)
    #expect(environment.sync != nil)

    #expect(await environment.setAPIKey("   "), "빈 입력은 키를 지운다")

    #expect(environment.sync == nil)
    #expect(!environment.hasAPIKey)
    #expect(await keyStore.load() == nil)
    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
    guard case .skipped = await EnvironmentSyncConnection(environment).run() else {
      Issue.record("키를 지우면 동기화하지 않는다")
      return
    }
  }

  @Test func clearingAKeyThatIsNotThereChangesNothing() async throws {
    let (environment, _) = try await makeSyncedEnvironment(key: nil)

    #expect(await environment.setAPIKey(nil) == false)

    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  // MARK: - 서버 주소가 바뀔 때

  @Test func changingTheServerResetsThePullPosition() async throws {
    let (environment, todoID) = try await makeSyncedEnvironment()

    #expect(await environment.setServerURL(newServer))

    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
    #expect(environment.hasAPIKey, "주소를 바꿔도 키는 그대로다")
    #expect(environment.sync != nil)
  }

  @Test func disconnectingFromTheServerResetsThePullPosition() async throws {
    let (environment, todoID) = try await makeSyncedEnvironment()

    #expect(await environment.setServerURL(nil))

    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
    #expect(environment.sync == nil)
  }

  @Test func savingTheSameServerKeepsThePullPosition() async throws {
    let (environment, _) = try await makeSyncedEnvironment()

    #expect(await environment.setServerURL(oldServer))
    // 경로가 달라도 원점이 같으면 같은 서버다.
    #expect(await environment.setServerURL(URL(string: "http://127.0.0.1:8080/api/v1")))

    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func aRejectedServerAddressKeepsThePullPosition() async throws {
    let (environment, _) = try await makeSyncedEnvironment()

    #expect(await environment.setServerURL(URL(string: "ftp://127.0.0.1:8080")) == false)

    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  // MARK: - 도는 일과 겹칠 때

  @Test func aPullStillInFlightWhenTheKeyChangesCannotMoveThePullPosition() async throws {
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey, pullNextSeq: 9, holdsPull: true)
    let (environment, _) = try await makeSyncedEnvironment(transport: transport)
    let sync = try #require(environment.sync)

    // 옛 키로 pull을 보내 응답을 기다리는 사이 키를 바꾼다.
    let run = Task { await sync.syncNow() }
    #expect(await waitUntil { await transport.pullIsHeld })
    #expect(await environment.setAPIKey(otherFakeAPIKey))
    await transport.releasePull()
    let outcome = await run.value

    #expect(outcome == .offline, "되돌려진 뒤에 도착한 응답은 쓰지 않는다")
    #expect(try await environment.store.lastPulledSeq() == 0, "옛 연결의 응답 번호(9)가 새 연결의 위치가 되지 않는다")
  }

  @Test func aPullStillInFlightWhenTheServerChangesCannotMoveThePullPosition() async throws {
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey, pullNextSeq: 9, holdsPull: true)
    let (environment, _) = try await makeSyncedEnvironment(transport: transport)
    let sync = try #require(environment.sync)

    let run = Task { await sync.syncNow() }
    #expect(await waitUntil { await transport.pullIsHeld })
    #expect(await environment.setServerURL(newServer))
    await transport.releasePull()
    let outcome = await run.value

    #expect(outcome == .offline)
    #expect(try await environment.store.lastPulledSeq() == 0)
  }

  @Test func aPushStillInFlightWhenTheKeyChangesDoesNotPullFromTheOldConnection() async throws {
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey, pullNextSeq: 9, holdsPush: true)
    let (environment, todoID) = try await makeSyncedEnvironment(transport: transport)
    let sync = try #require(environment.sync)

    // 옛 키로 올리는 중에(응답을 기다리는 사이) 키를 바꾼다. 응답이 돌아온 뒤 같은 실행이 옛 서버에서 pull을 이어 하면 안 된다.
    let run = Task { await sync.syncNow() }
    #expect(await waitUntil { await transport.pushIsHeld })
    #expect(await environment.setAPIKey(otherFakeAPIKey))
    await transport.releasePush()
    let outcome = await run.value

    #expect(outcome == .offline, "되돌려진 뒤에 도착한 응답은 쓰지 않는다")
    #expect(await transport.syncRequests.map(\.path) == ["/api/v1/sync/push"], "옛 연결로 pull을 보내지 않는다")
    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
  }

  @Test func aPushStillInFlightWhenTheServerChangesDoesNotPullFromTheOldConnection() async throws {
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey, pullNextSeq: 9, holdsPush: true)
    let (environment, todoID) = try await makeSyncedEnvironment(transport: transport)
    let sync = try #require(environment.sync)

    let run = Task { await sync.syncNow() }
    #expect(await waitUntil { await transport.pushIsHeld })
    #expect(await environment.setServerURL(newServer))
    await transport.releasePush()
    let outcome = await run.value

    #expect(outcome == .offline)
    #expect(await transport.syncRequests.map(\.path) == ["/api/v1/sync/push"])
    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
  }

  @Test func aRunStartedWhileTheKeyIsBeingChangedDoesNotUseTheOldConnection() async throws {
    // 키를 저장하는 도중(받은 위치는 이미 되돌렸고 새 엔진은 아직 없다)에 시작한 실행이 옛 키와 옛 엔진으로 돌아
    // 옛 서버의 번호를 다시 쓰면 안 된다.
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey, pullNextSeq: 9)
    let keyStore = HoldingKeyStore(fakeAPIKey)
    let (environment, _) = try await makeSyncedEnvironment(transport: transport, keyStore: keyStore)
    await keyStore.holdSaves()

    let change = Task { await environment.setAPIKey(otherFakeAPIKey) }
    #expect(await waitUntil { await keyStore.saveIsHeld })
    let attempt = await EnvironmentSyncConnection(environment).run()
    guard case .skipped = attempt else {
      Issue.record("바꾸는 도중에는 새 실행을 시작하지 않는다")
      return
    }
    #expect(await transport.syncRequestCount == 0)
    #expect(try await environment.store.lastPulledSeq() == 0)

    await keyStore.releaseSave()
    #expect(await change.value)

    guard case .finished(let outcome) = await EnvironmentSyncConnection(environment).run() else {
      Issue.record("바꾼 뒤에는 새 키로 돈다")
      return
    }
    #expect(outcome == .unauthorized, "서버는 옛 키만 받아들인다")
    #expect(await transport.syncAuthorizations == ["Bearer \(otherFakeAPIKey)"], "올리기부터 새 키로 나간다")
  }

  @Test func twoChangesAtOnceRunOneAfterTheOther() async throws {
    let keyStore = CountingKeyStore()
    let environment = try AppEnvironment(mode: .test, keyStore: keyStore)

    async let first = environment.setAPIKey(fakeAPIKey)
    async let second = environment.setAPIKey(fakeAPIKey)
    let changed = await [first, second]

    #expect(changed.filter { $0 }.count == 1, "나중 것은 먼저 것이 저장한 값과 같아 바꾸지 않는다")
    #expect(await keyStore.saveCount == 1)
  }

  // MARK: - 주소와 키를 함께 바꿀 때

  @Test func changingTheServerAndTheKeyTogetherIsOneChange() async throws {
    let keyStore = CountingKeyStore()
    await keyStore.save(fakeAPIKey)
    let (environment, todoID) = try await makeSyncedEnvironment(keyStore: keyStore)
    let savesBefore = await keyStore.saveCount

    #expect(await environment.setConnection(url: newServer, key: "  \(otherFakeAPIKey)\n") == .changed)

    #expect(environment.serverURL == newServer)
    #expect(environment.hasAPIKey)
    #expect(await keyStore.load() == otherFakeAPIKey, "키는 앞뒤 공백을 뗀 채 저장된다")
    #expect(await keyStore.saveCount == savesBefore + 1)
    #expect(environment.sync != nil)
    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
  }

  @Test func theNewAddressIsNeverPairedWithTheOldKey() async throws {
    let transport = ScriptedTransport(acceptedKey: otherFakeAPIKey)
    let (environment, _) = try await makeSyncedEnvironment(transport: transport)

    #expect(await environment.setConnection(url: newServer, key: otherFakeAPIKey) == .changed)
    guard case .finished(let outcome) = await EnvironmentSyncConnection(environment).run() else {
      Issue.record("새 연결로 동기화가 돌아야 한다")
      return
    }

    #expect(outcome == .synced)
    let requests = await transport.syncRequests
    #expect(!requests.isEmpty)
    #expect(requests.allSatisfy { $0.host == "192.168.0.2" && $0.authorization == "Bearer \(otherFakeAPIKey)" }, "\(requests)")
  }

  @Test func theKeyIsWrittenBeforeTheAddressIsApplied() async throws {
    // 키를 쓰는 사이에는 연결이 없고 주소도 아직 옛 것이다. 그 사이 앱이 끝나도 옛 키가 새 호스트로 가지 않는다.
    let keyStore = HoldingKeyStore(fakeAPIKey)
    let (environment, _) = try await makeSyncedEnvironment(keyStore: keyStore)
    await keyStore.holdSaves()

    let change = Task { await environment.setConnection(url: newServer, key: otherFakeAPIKey) }
    #expect(await waitUntil { await keyStore.saveIsHeld })
    #expect(environment.sync == nil, "바꾸는 사이에는 옛 연결로 새 실행이 시작되지 않는다")
    #expect(environment.serverURL == oldServer, "주소는 키가 저장된 뒤에야 바뀐다")
    await keyStore.releaseSave()

    #expect(await change.value == .changed)
    #expect(environment.serverURL == newServer)
  }

  @Test func anUnusableAddressLeavesTheKeyAndTheAddressAlone() async throws {
    let keyStore = CountingKeyStore()
    await keyStore.save(fakeAPIKey)
    let (environment, _) = try await makeSyncedEnvironment(keyStore: keyStore)
    let savesBefore = await keyStore.saveCount

    #expect(await environment.setConnection(url: URL(string: "ftp://192.168.0.2:8080"), key: otherFakeAPIKey) == .unusableAddress)

    #expect(environment.serverURL == oldServer)
    #expect(await keyStore.load() == fakeAPIKey)
    #expect(await keyStore.saveCount == savesBefore, "키 보관소에 쓰지 않는다")
    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func theSameAddressAndKeyChangeNothing() async throws {
    let (environment, _) = try await makeSyncedEnvironment()

    #expect(await environment.setConnection(url: oldServer.appending(path: "api/v1"), key: " \(fakeAPIKey) ") == .unchanged)

    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func disconnectingAndClearingTheKeyAtOnceIsOneChange() async throws {
    let (environment, todoID) = try await makeSyncedEnvironment()

    #expect(await environment.setConnection(url: nil, key: nil) == .changed)

    #expect(environment.serverURL == nil)
    #expect(!environment.hasAPIKey)
    #expect(environment.sync == nil)
    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
  }

  @Test func aKeyTheStoreDroppedKeepsTheOldAddressAndTheStoredKey() async throws {
    // 쓰기가 받아들여지지 않으면 보관소에는 옛 키가 그대로다. 주소만 바뀌어 (새 주소, 옛 키)가 되면 안 된다.
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)
    let (environment, _) = try await makeSyncedEnvironment(transport: transport, keyStore: DroppingKeyStore(fakeAPIKey))

    #expect(await environment.setConnection(url: newServer, key: otherFakeAPIKey) == .keyNotStored)

    #expect(environment.serverURL == oldServer)
    #expect(environment.hasAPIKey)
    guard case .finished(let outcome) = await EnvironmentSyncConnection(environment).run() else {
      Issue.record("옛 연결은 그대로 동기화된다")
      return
    }
    #expect(outcome == .synced)
    let requests = await transport.syncRequests
    #expect(!requests.isEmpty)
    #expect(requests.allSatisfy { $0.host == "127.0.0.1" && $0.authorization == "Bearer \(fakeAPIKey)" }, "\(requests)")
  }

  @Test func theMemoryKeyFollowsWhatTheStoreActuallyHolds() async throws {
    // 보관소가 쓰기를 받아들이지 않는다: 메모리의 키가 보관소와 어긋나지 않는다.
    let keep = try await makeSyncedEnvironment(keyStore: DroppingKeyStore(fakeAPIKey)).environment
    #expect(await keep.setAPIKey(otherFakeAPIKey) == false, "바뀐 것이 없다")
    #expect(keep.hasAPIKey)
    #expect(keep.sync != nil)

    let empty = try AppEnvironment(mode: .test, keyStore: DroppingKeyStore(nil))
    #expect(await empty.setServerURL(oldServer))
    #expect(await empty.setAPIKey(fakeAPIKey) == false)
    #expect(!empty.hasAPIKey, "저장되지 않은 키를 있는 것으로 보지 않는다")
    #expect(empty.sync == nil)

    let clear = try await makeSyncedEnvironment(keyStore: DroppingKeyStore(fakeAPIKey)).environment
    #expect(await clear.setAPIKey(nil) == false, "지우지 못했다")
    #expect(clear.hasAPIKey)
  }

  // MARK: - 앱을 켠 직후

  @Test func theSavedKeyIsLoadedBeforeTheFirstSync() async throws {
    // 키체인 읽기는 비동기다. 앱을 켠 직후 첫 동기화가 읽기보다 앞서 `.skipped`로 지나가면 안 된다.
    let suite = "ThinkTodoTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)
    let environment = try AppEnvironment(
      mode: .inMemory, defaults: defaults, transport: ScriptedTransport(acceptedKey: fakeAPIKey),
      keyStore: InMemoryAPIKeyStore(fakeAPIKey))

    guard case .finished(let outcome) = await EnvironmentSyncConnection(environment).run() else {
      Issue.record("저장된 키가 있으면 첫 동기화가 건너뛰지 않는다")
      return
    }

    #expect(outcome == .synced)
    #expect(environment.hasAPIKey)
  }

  @Test func theKeyIsNeverPartOfTheEnvironmentsOutput() async throws {
    // 기본 리플렉션은 저장 프로퍼티를 그대로 찍는다(`apiKey`, 키 보관소). `dump`로 키가 새지 않아야 한다.
    let (environment, _) = try await makeSyncedEnvironment()
    #expect(environment.hasAPIKey)
    #expect(environment.serverURL != nil)
    #expect(environment.sync != nil)

    var dumped = ""
    dump(environment, to: &dumped)

    #expect(!dumped.contains(fakeAPIKey))
    #expect(!String(describing: environment).contains(fakeAPIKey))
    #expect(!String(reflecting: environment).contains(fakeAPIKey))
  }

  @Test func theKeyNeverReachesUserDefaults() async throws {
    let suite = "ThinkTodoTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let environment = try AppEnvironment(mode: .test, defaults: defaults)

    #expect(await environment.setServerURL(oldServer))
    #expect(await environment.setAPIKey(fakeAPIKey))

    let domain = try #require(defaults.persistentDomain(forName: suite))
    #expect(domain[AppEnvironment.serverURLKey] != nil, "주소는 여기 있다(제대로 된 곳을 보고 있다)")
    #expect(!"\(domain)".contains(fakeAPIKey), "키는 UserDefaults에 없다")
    #expect(!"\(defaults.dictionaryRepresentation())".contains(fakeAPIKey))
  }

  // MARK: - 연결 확인

  @Test func checkConnectionUsesTheSavedValues() async throws {
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey)
    let environment = try AppEnvironment(mode: .test, transport: transport, keyStore: InMemoryAPIKeyStore(fakeAPIKey))
    await environment.ready()
    #expect(await environment.checkConnection() == nil, "서버 주소가 없으면 확인할 곳이 없다")

    #expect(await environment.setServerURL(oldServer))
    #expect(await environment.checkConnection() == .ok)

    #expect(await environment.setAPIKey(otherFakeAPIKey))
    #expect(await environment.checkConnection() == .keyRejected)

    #expect(await environment.setAPIKey(nil))
    #expect(await environment.checkConnection() == .reachableWithoutKey)
  }
}
