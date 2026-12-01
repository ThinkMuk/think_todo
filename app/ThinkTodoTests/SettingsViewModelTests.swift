import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@MainActor
@Suite struct SettingsViewModelTests {
  private let day = CalendarDate(year: 2026, month: 12, day: 1)

  private func makeModel(
    connection: any SyncConnection = FakeSyncConnection(), clock: ManualClock = ManualClock(),
    environment: AppEnvironment? = nil
  ) throws -> (model: SettingsViewModel, environment: AppEnvironment, scheduler: SyncScheduler) {
    let environment = try environment ?? AppEnvironment(mode: .test)
    let scheduler = SyncScheduler(connection: connection, timing: .init(sleep: { try await clock.sleep(for: $0) }))
    return (SettingsViewModel(environment: environment, scheduler: scheduler), environment, scheduler)
  }

  // MARK: - 올리지 못한 변경

  @Test func unsyncedCountFollowsPendingRecords() async throws {
    let (model, environment, _) = try makeModel()
    #expect(model.unsyncedCount == nil, "읽기 전에는 모른다")

    await model.refresh()
    #expect(model.unsyncedCount == 0)

    _ = try await environment.service.addTodo(title: "빨래", date: day, categoryId: nil)
    _ = try await environment.service.addTodo(title: "청소", date: day, categoryId: nil)
    await model.refresh()
    #expect(model.unsyncedCount == 2)

    try await environment.store.markPushed(try await environment.store.pending(limit: 500))
    await model.refresh()
    #expect(model.unsyncedCount == 0)
  }

  // MARK: - 마지막 동기화 시각

  @Test func lastSyncedTextShowsNeverOrTheTime() throws {
    #expect(SettingsViewModel.lastSyncedText(nil) == "아직 동기화하지 않았어요")

    var parts = DateComponents(year: 2026, month: 11, day: 30, hour: 15, minute: 5)
    parts.calendar = Calendar(identifier: .gregorian)
    let date = try #require(parts.date)
    let text = SettingsViewModel.lastSyncedText(date)
    #expect(text.contains("11월 30일"), "\(text)")
    #expect(text.contains("5"), "\(text)")
  }

  @Test func modelShowsTheSchedulersLastSyncAndRejection() async throws {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.synced), .finished(.pushRejected)]
    let (model, _, scheduler) = try makeModel(connection: connection)
    #expect(model.lastSyncedText == "아직 동기화하지 않았어요")
    #expect(!model.hasRejectedChanges)

    scheduler.syncNow()
    await settle()
    #expect(model.lastSyncedText != "아직 동기화하지 않았어요")
    #expect(!model.hasRejectedChanges)

    scheduler.syncNow()
    await settle()
    #expect(model.hasRejectedChanges)
  }

  @Test func modelShowsWhetherTheKeyWasRejected() async throws {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized), .finished(.synced)]
    let (model, _, scheduler) = try makeModel(connection: connection)
    #expect(!model.keyRejected)

    scheduler.syncNow()
    await settle()
    #expect(model.keyRejected)

    model.syncNow()
    await settle()
    #expect(!model.keyRejected)
  }

  // MARK: - 서버 주소

  @Test func savingServerKeepsOnlyTheOrigin() async throws {
    let (model, environment, _) = try makeModel()
    #expect(model.serverText == "")
    #expect(!model.hasServer)

    model.serverText = "  http://127.0.0.1:8080/api/v1  "
    await model.saveServer()

    #expect(environment.serverURL == URL(string: "http://127.0.0.1:8080"))
    #expect(model.serverText == "http://127.0.0.1:8080")
    #expect(model.hasServer)
    #expect(model.errorMessage == nil)
  }

  @Test func savingServerWithoutSchemeIsRejected() async throws {
    let (model, environment, _) = try makeModel()

    model.serverText = "192.168.0.2:8080"
    await model.saveServer()

    #expect(environment.serverURL == nil)
    #expect(model.errorMessage != nil)
  }

  @Test func emptyServerDisconnectsFromTheServer() async throws {
    let (model, environment, _) = try makeModel()
    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()
    #expect(environment.serverURL != nil)

    model.serverText = "   "
    await model.saveServer()

    #expect(environment.serverURL == nil)
    #expect(!model.hasServer)
    #expect(model.errorMessage == nil)
  }

  @Test func savingAChangedServerStartsANewSession() async throws {
    let (model, _, scheduler) = try makeModel()
    let before = scheduler.sessionGeneration

    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()

    #expect(scheduler.sessionGeneration != before, "주소를 바꾸는 사이 끝난 옛 서버의 401이 새 연결을 건드리지 않는다")
  }

  @Test func savingTheSameServerDoesNotStartANewSession() async throws {
    let (model, _, scheduler) = try makeModel()
    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()
    let before = scheduler.sessionGeneration

    model.serverText = "http://127.0.0.1:8080/api/v1"
    await model.saveServer()

    #expect(scheduler.sessionGeneration == before)
  }

  // MARK: - 암호화하지 않은 주소 경고

  /// 키가 암호화 없이 바깥 네트워크로 나가는 주소.
  nonisolated private static let plaintextRemoteAddresses = [
    "http://example.com",
    "http://sync.example.com:8080",
    "HTTP://Example.COM",
    "  http://203.0.113.5:8080  ",
    "http://8.8.8.8",
    "http://172.15.0.1",  // 사설 대역(172.16/12) 바로 아래
    "http://172.32.0.1",  // 사설 대역 바로 위
    "http://169.253.0.1",
    "http://192.169.0.1",
    "http://11.0.0.1",
    "http://192.168.0.2.example.com",  // 사설 주소처럼 보이는 이름
    "http://10.0.0.1.example.com",
    "http://localhost.example.com",
    "http://example.local.com",
    "http://[2001:db8::1]:8080",
    "http://010.0.0.1",  // 8진수로 읽는 해석기에서는 8.0.0.1
    "http://0x7f.0.0.1",
    "http://256.0.0.1",
  ]

  /// 경고할 필요가 없는 주소: https이거나, 이 기기·사설망·링크 로컬이거나, 쓸 수 없는 값.
  nonisolated private static let quietAddresses = [
    "https://example.com",
    "HTTPS://example.com:8443",
    "http://localhost",
    "http://localhost:8080",
    "http://LocalHost:8080",
    "http://127.0.0.1:8080",
    "http://127.255.255.254",
    "http://[::1]:8080",
    "http://10.0.0.5:8080",
    "http://10.255.255.255",
    "http://172.16.0.1",
    "http://172.31.255.255",
    "http://192.168.0.2:8080",
    "http://169.254.10.20",
    "http://think-mac.local:8080",
    "http://think-mac.local.:8080",
    "http://[fe80::1]:8080",
    "http://[fd00::1]:8080",
    "https://192.168.0.2",
    "",
    "   ",
    "192.168.0.2:8080",
    "example.com",
    "ftp://example.com",
  ]

  @Test(arguments: plaintextRemoteAddresses)
  func aPlaintextAddressOutsideTheLocalNetworkIsFlagged(address: String) {
    #expect(SettingsViewModel.sendsKeyInPlaintext(to: address), "\(address)")
  }

  @Test(arguments: quietAddresses)
  func httpsLocalAndPrivateAddressesAreNotFlagged(address: String) {
    #expect(!SettingsViewModel.sendsKeyInPlaintext(to: address), "\(address)")
  }

  @Test func theWarningFollowsTheTypedAddress() async throws {
    let (model, _, _) = try makeModel()
    #expect(!model.showsPlaintextWarning, "주소가 없으면 경고할 것이 없다")

    model.serverText = "http://sync.example.com"
    #expect(model.showsPlaintextWarning, "저장하기 전에도 입력한 주소로 알린다")

    model.serverText = "https://sync.example.com"
    #expect(!model.showsPlaintextWarning)

    model.serverText = "http://192.168.0.2:8080"
    #expect(!model.showsPlaintextWarning)
  }

  @Test func theWarningFollowsTheSavedAddressUntilItIsReplaced() async throws {
    let (model, _, _) = try makeModel()
    model.serverText = "http://sync.example.com"
    await model.saveServer()
    #expect(model.showsPlaintextWarning, "저장된 주소로 키가 지금 평문으로 나간다")

    // 입력을 안전한 주소로 고쳤어도 저장하기 전까지는 저장된 주소가 쓰인다.
    model.serverText = "https://sync.example.com"
    #expect(model.showsPlaintextWarning)

    await model.saveServer()
    #expect(!model.showsPlaintextWarning)
  }

  @Test func aPlaintextAddressIsWarnedAboutButStillSaved() async throws {
    let (model, environment, _) = try makeModel()

    model.serverText = "http://sync.example.com"
    await model.saveServer()

    #expect(environment.serverURL == URL(string: "http://sync.example.com"), "경고는 저장을 막지 않는다")
    #expect(model.errorMessage == nil)
    #expect(model.showsPlaintextWarning)
  }

  // MARK: - 키

  @Test func savingTheKeyGoesThroughTheScheduler() async throws {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized)]
    let (model, environment, scheduler) = try makeModel(connection: connection)
    // 앞서 다른 키가 거절됐다.
    scheduler.syncNow()
    await settle()
    #expect(scheduler.keyRejected)
    #expect(!model.hasKey)
    let before = scheduler.sessionGeneration

    model.keyText = "  \(fakeAPIKey)\n"
    #expect(model.hasUnsavedEdits)
    await model.saveKey()
    await settle()

    #expect(model.hasKey)
    #expect(environment.hasAPIKey)
    #expect(model.keyText == "", "저장하면 입력칸을 비운다")
    #expect(!model.hasUnsavedEdits)
    #expect(scheduler.sessionGeneration != before, "옛 키로 도는 실행의 401이 새 키를 건드리지 않는다")
    #expect(!scheduler.keyRejected, "키를 바꾸면 거절 표시가 풀린다")
    #expect(connection.runCount == 2, "새 키로 곧바로 동기화해 본다")
    #expect(model.errorMessage == nil)
  }

  @Test func savingTheSameKeyDoesNotStartANewSession() async throws {
    let (model, _, scheduler) = try await makeSyncedModel()
    let before = scheduler.sessionGeneration

    model.keyText = fakeAPIKey
    await model.saveKey()

    #expect(scheduler.sessionGeneration == before)
    #expect(model.keyText == "")
    #expect(model.hasKey)
  }

  @Test func anEmptyKeyInputChangesNothing() async throws {
    let (model, environment, scheduler) = try await makeSyncedModel()
    let before = scheduler.sessionGeneration

    model.keyText = "   "
    #expect(!model.keyTextIsEdited)
    await model.saveKey()

    #expect(model.hasKey, "빈 입력은 키를 지우지 않는다(지우기는 따로 있다)")
    #expect(scheduler.sessionGeneration == before)
    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func clearingTheKeyStopsSyncAndKeepsLocalData() async throws {
    let (model, environment, scheduler) = try await makeSyncedModel()
    #expect(environment.sync != nil)
    let before = scheduler.sessionGeneration

    await model.clearKey()

    #expect(!model.hasKey)
    #expect(!model.canSync)
    #expect(environment.sync == nil)
    #expect(scheduler.sessionGeneration != before)
    #expect(try await environment.store.lastPulledSeq() == 0)
    #expect(try await environment.store.pending(limit: 100).todos.count == 1, "올리지 못한 변경은 그대로 둔다")
    #expect(model.unsyncedCount == 1)
  }

  /// 서버 주소와 키가 저장돼 있고(옛 서버, 옛 키), 올리지 못한 할 일이 하나 있는 환경. 스케줄러는 실제 연결을 쓴다.
  /// 서버는 `otherFakeAPIKey`만 받아들인다. 전송이 모든 push·pull 요청의 호스트와 `Authorization`을 기록한다.
  private func makeRealConnectionModel(
    keyStore: any APIKeyStore
  ) async throws -> (
    model: SettingsViewModel, environment: AppEnvironment, scheduler: SyncScheduler, transport: ScriptedTransport
  ) {
    let transport = ScriptedTransport(acceptedKey: otherFakeAPIKey)
    let environment = try AppEnvironment(mode: .test, transport: transport, keyStore: keyStore)
    await environment.ready()
    #expect(await environment.setServerURL(URL(string: "http://127.0.0.1:8080")))
    _ = try await environment.service.addTodo(title: "빨래", date: day, categoryId: nil)
    let scheduler = SyncScheduler(connection: EnvironmentSyncConnection(environment))
    return (SettingsViewModel(environment: environment, scheduler: scheduler), environment, scheduler, transport)
  }

  @Test func savingTheAddressAndTheKeyTogetherNeverSendsTheOldKeyToTheNewHost() async throws {
    let (model, _, scheduler, transport) = try await makeRealConnectionModel(keyStore: InMemoryAPIKeyStore(fakeAPIKey))
    let before = scheduler.sessionGeneration

    model.serverText = "http://192.168.0.2:8080"
    model.keyText = otherFakeAPIKey
    await model.save()
    #expect(await waitUntil { scheduler.finishedRuns >= 1 && !scheduler.isSyncing })
    await settle()

    let requests = await transport.syncRequests
    #expect(!requests.isEmpty, "새 연결로 동기화해 본다")
    #expect(requests.allSatisfy { $0.host == "192.168.0.2" }, "옛 서버로는 아무것도 나가지 않는다: \(requests)")
    #expect(
      requests.allSatisfy { $0.authorization == "Bearer \(otherFakeAPIKey)" },
      "새 주소로 나가는 요청은 새 키만 단다(옛 키가 새 호스트로 가지 않는다): \(requests.map(\.authorization))")
    #expect(scheduler.sessionGeneration == before + 1, "연결 변경은 한 번으로 알린다")
    #expect(scheduler.lastOutcome == .synced)
    #expect(model.errorMessage == nil)
    #expect(model.keyText == "")
    #expect(model.serverText == "http://192.168.0.2:8080")
  }

  @Test func savingTheAddressAndAKeyTheStoreDroppedKeepsTheOldConnectionAndTheInput() async throws {
    // 키 보관소가 새 키를 저장하지 않는다(키체인 쓰기 실패). 주소만 새 것이 되어 옛 키가 새 호스트로 가면 안 된다.
    let (model, environment, scheduler, transport) = try await makeRealConnectionModel(
      keyStore: DroppingKeyStore(fakeAPIKey))
    let before = scheduler.sessionGeneration

    model.serverText = "http://192.168.0.2:8080"
    model.keyText = otherFakeAPIKey
    await model.save()
    await settle()

    #expect(environment.serverURL == URL(string: "http://127.0.0.1:8080"), "키가 저장되지 않았으면 주소도 바꾸지 않는다")
    #expect(model.hasKey, "보관소에 실제로 있는 것은 옛 키다")
    #expect(model.errorMessage != nil)
    #expect(!(model.errorMessage ?? "").contains(otherFakeAPIKey))
    #expect(model.serverText == "http://192.168.0.2:8080", "입력은 남겨 다시 시도할 수 있다")
    #expect(model.keyText == otherFakeAPIKey)
    #expect(scheduler.sessionGeneration == before)
    let requests = await transport.syncRequests
    #expect(!requests.contains { $0.host == "192.168.0.2" }, "새 호스트로는 아무것도 나가지 않는다: \(requests)")
  }

  @Test func anUnusableAddressStoresNeitherTheServerNorTheKey() async throws {
    let (model, environment, _) = try makeModel()

    // 쓸 수 없는 주소면 키도 저장하지 않는다(입력은 그대로 남아 고칠 수 있다).
    model.serverText = "192.168.0.2:8080"
    model.keyText = fakeAPIKey
    await model.save()
    #expect(model.errorMessage != nil)
    #expect(environment.serverURL == nil)
    #expect(!model.hasKey)
    #expect(model.keyText == fakeAPIKey)

    model.dismissError()
    model.serverText = "http://127.0.0.1:8080"
    await model.save()
    #expect(model.errorMessage == nil)
    #expect(environment.serverURL == URL(string: "http://127.0.0.1:8080"))
    #expect(model.hasKey)
    #expect(model.canSync)
    #expect(model.keyText == "")
  }

  @Test func twoKeySavesAtOnceRunOnlyOnce() async throws {
    // 엔터와 저장 버튼이 거의 동시에 눌려도 키 바꾸기는 한 번만 돈다.
    let keyStore = CountingKeyStore()
    let environment = try AppEnvironment(mode: .test, keyStore: keyStore)
    let (model, _, scheduler) = try makeModel(environment: environment)
    let before = scheduler.sessionGeneration
    model.keyText = fakeAPIKey

    async let first: Void = model.saveKey()
    async let second: Void = model.saveKey()
    _ = await (first, second)

    #expect(await keyStore.saveCount == 1)
    #expect(scheduler.sessionGeneration == before + 1, "스케줄러에도 한 번만 알린다")
    #expect(!model.isSavingKey)
    #expect(model.hasKey)
  }

  @Test func twoServerSavesAtOnceRunOnlyOnce() async throws {
    let (model, environment, scheduler) = try makeModel()
    let before = scheduler.sessionGeneration
    model.serverText = "http://127.0.0.1:8080"

    async let first: Void = model.saveServer()
    async let second: Void = model.saveServer()
    _ = await (first, second)

    #expect(scheduler.sessionGeneration == before + 1)
    #expect(!model.isSavingServer)
    #expect(environment.serverURL == URL(string: "http://127.0.0.1:8080"))
  }

  // MARK: - 연결 확인

  /// 서버 주소와 키가 저장돼 있고 서버가 `acceptedKey`만 받아들이는 환경 위의 설정 모델.
  private func makeCheckableModel(
    acceptedKey: String?, savedKey: String?, connection: FakeSyncConnection = FakeSyncConnection(),
    holdsHealth: Bool = false
  ) async throws -> (
    model: SettingsViewModel, environment: AppEnvironment, scheduler: SyncScheduler, transport: ScriptedTransport
  ) {
    let transport = ScriptedTransport(acceptedKey: acceptedKey, holdsHealth: holdsHealth)
    let environment = try AppEnvironment(mode: .test, transport: transport, keyStore: InMemoryAPIKeyStore(savedKey))
    let (model, _, scheduler) = try makeModel(connection: connection, environment: environment)
    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()
    return (model, environment, scheduler, transport)
  }

  @Test func connectionCheckDistinguishesUnreachableRejectedAndOk() async throws {
    // 서버 주소가 없다: 확인할 곳이 없다.
    let (empty, _, _) = try makeModel()
    await empty.checkConnection()
    #expect(empty.connectionMessage == "먼저 서버 주소를 저장해 주세요.")

    // 서버에 닿지 않는다(테스트 환경의 전송은 어떤 요청도 내보내지 않는다).
    let (unreachable, _, _) = try makeModel()
    unreachable.serverText = "http://127.0.0.1:8080"
    await unreachable.saveServer()
    await unreachable.checkConnection()
    #expect(unreachable.connectionMessage == SettingsViewModel.message(for: .unreachable))

    // 서버에는 닿지만 키가 없다.
    let (noKey, _, _, _) = try await makeCheckableModel(acceptedKey: fakeAPIKey, savedKey: nil)
    await noKey.checkConnection()
    #expect(noKey.connectionMessage == SettingsViewModel.message(for: .reachableWithoutKey))

    // 서버가 키를 거절한다.
    let (rejected, _, _, _) = try await makeCheckableModel(
      acceptedKey: fakeAPIKey, savedKey: otherFakeAPIKey)
    await rejected.checkConnection()
    #expect(rejected.connectionMessage == SettingsViewModel.message(for: .keyRejected))

    // 정상.
    let (ok, _, _, _) = try await makeCheckableModel(acceptedKey: fakeAPIKey, savedKey: fakeAPIKey)
    await ok.checkConnection()
    #expect(ok.connectionMessage == SettingsViewModel.message(for: .ok))
    #expect(!ok.isCheckingConnection)

    // 서로 다른 문장이어야 사용자가 가를 수 있다.
    let messages = [
      empty.connectionMessage, unreachable.connectionMessage, noKey.connectionMessage,
      rejected.connectionMessage, ok.connectionMessage,
    ]
    #expect(Set(messages.compactMap { $0 }).count == 5)
  }

  @Test func serverErrorMessageNamesTheStatusWithoutTheKey() {
    let message = SettingsViewModel.message(for: .serverError(status: 503))
    #expect(message.contains("503"))
    #expect(SettingsViewModel.message(for: .serverError(status: 500)) != message)
  }

  @Test func anOkConnectionCheckClearsTheRejectionAndSyncs() async throws {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.unauthorized)]
    let (model, _, scheduler, _) = try await makeCheckableModel(
      acceptedKey: fakeAPIKey, savedKey: fakeAPIKey, connection: connection)
    // 서버 주소를 저장하며 시작한 첫 동기화가 거절됐다.
    await settle()
    #expect(scheduler.keyRejected)
    #expect(connection.runCount == 1)

    await model.checkConnection()
    await settle()

    #expect(!scheduler.keyRejected)
    #expect(connection.runCount == 2, "키가 맞으면 곧바로 동기화한다")
  }

  @Test func aConnectionCheckFinishingAfterTheKeyChangedIsDropped() async throws {
    let (model, _, scheduler, transport) = try await makeCheckableModel(
      acceptedKey: fakeAPIKey, savedKey: fakeAPIKey, holdsHealth: true)
    await settle()

    // 옛 키로 확인하는 사이 사용자가 키를 바꿨다.
    let check = Task { await model.checkConnection() }
    #expect(await waitUntil { await transport.healthIsHeld })
    model.keyText = otherFakeAPIKey
    await model.saveKey()
    await transport.releaseHealth()
    await check.value

    #expect(model.connectionMessage == nil, "옛 키에 대한 결과는 보이지 않는다")
    #expect(!model.isCheckingConnection)
    #expect(!scheduler.keyRejected)
  }

  @Test func changingTheKeyOrServerClearsTheLastConnectionMessage() async throws {
    let (model, _, _, _) = try await makeCheckableModel(acceptedKey: fakeAPIKey, savedKey: fakeAPIKey)
    await model.checkConnection()
    #expect(model.connectionMessage != nil)

    model.keyText = otherFakeAPIKey
    await model.saveKey()
    #expect(model.connectionMessage == nil)

    await model.checkConnection()
    #expect(model.connectionMessage == SettingsViewModel.message(for: .keyRejected))
    model.serverText = "http://192.168.0.2:8080"
    await model.saveServer()
    #expect(model.connectionMessage == nil)
  }

  @Test func theKeyIsNeverPutInAMessage() async throws {
    // 거절되는 키와 받아들여지는 키 모두에서, 화면에 보이는 문장에 키가 들어가지 않는다.
    for (accepted, saved) in [(fakeAPIKey, fakeAPIKey), (otherFakeAPIKey, fakeAPIKey)] {
      let (model, _, scheduler, _) = try await makeCheckableModel(acceptedKey: accepted, savedKey: nil)
      model.keyText = saved
      await model.save()
      await model.checkConnection()
      scheduler.syncNow()
      await settle()

      let shown = [model.errorMessage, model.connectionMessage, model.serverText, model.lastSyncedText]
      for text in shown { #expect(!(text ?? "").contains(saved)) }
      #expect(model.keyText == "", "저장한 키는 입력칸에도 남지 않는다")
      #expect(model.savedServerText == "http://127.0.0.1:8080")
    }

    // 쓸 수 없는 주소로 저장이 막혀도 오류 문장에 키가 없다.
    let (model, _, _) = try makeModel()
    model.serverText = "not a server"
    model.keyText = fakeAPIKey
    await model.save()
    #expect(model.errorMessage != nil)
    #expect(!(model.errorMessage ?? "").contains(fakeAPIKey))

    // 문장 자체도 키를 받을 자리가 없다.
    let all: [ConnectionCheckResult] = [.ok, .reachableWithoutKey, .keyRejected, .unreachable, .serverError(status: 500)]
    for result in all { #expect(!SettingsViewModel.message(for: result).contains(fakeAPIKey)) }
  }

  // MARK: - 받은 위치

  /// 서버에서 7번까지 받았고 올리지 못한 할 일이 하나 있는 환경(서버 주소와 키가 있다)과, 그 위의 설정 모델.
  private func makeSyncedModel() async throws -> (
    model: SettingsViewModel, environment: AppEnvironment, scheduler: SyncScheduler
  ) {
    let environment = try AppEnvironment(mode: .test, keyStore: InMemoryAPIKeyStore(fakeAPIKey))
    await environment.ready()
    let (model, _, scheduler) = try makeModel(environment: environment)
    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()
    _ = try await environment.service.addTodo(title: "빨래", date: day, categoryId: nil)
    try await environment.store.setLastPulledSeq(7)
    return (model, environment, scheduler)
  }

  @Test func savingAChangedServerResetsThePullPositionAndKeepsLocalData() async throws {
    let (model, environment, _) = try await makeSyncedModel()

    model.serverText = "http://192.168.0.2:8080"
    await model.saveServer()

    #expect(try await environment.store.lastPulledSeq() == 0)
    #expect(try await environment.store.pending(limit: 100).todos.count == 1, "올리지 못한 변경은 그대로 둔다")
  }

  @Test func savingTheSameServerKeepsThePullPosition() async throws {
    let (model, environment, _) = try await makeSyncedModel()

    model.serverText = "http://127.0.0.1:8080/api/v1"
    await model.saveServer()

    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func aRejectedServerAddressKeepsThePullPosition() async throws {
    let (model, environment, _) = try await makeSyncedModel()

    model.serverText = "192.168.0.2:8080"
    await model.saveServer()

    #expect(model.errorMessage != nil)
    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func emptyServerResetsThePullPosition() async throws {
    let (model, environment, _) = try await makeSyncedModel()

    model.serverText = "   "
    await model.saveServer()

    #expect(try await environment.store.lastPulledSeq() == 0)
  }

  @Test func savingAChangedKeyResetsThePullPositionAndKeepsLocalData() async throws {
    let (model, environment, _) = try await makeSyncedModel()

    model.keyText = otherFakeAPIKey
    await model.saveKey()

    #expect(try await environment.store.lastPulledSeq() == 0)
    #expect(try await environment.store.pending(limit: 100).todos.count == 1, "올리지 못한 변경은 그대로 둔다")
    #expect(environment.sync != nil, "새 키로 다시 조립된다")
  }

  @Test func savingTheSameKeyKeepsThePullPosition() async throws {
    let (model, environment, _) = try await makeSyncedModel()

    model.keyText = fakeAPIKey
    await model.saveKey()

    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func aPullStillInFlightWhenTheKeyIsSavedCannotMoveThePullPosition() async throws {
    // 옛 키로 도는 pull의 응답이 새 키를 저장한 뒤에 도착해도 받은 위치가 그 번호로 움직이지 않는다.
    let transport = ScriptedTransport(acceptedKey: fakeAPIKey, pullNextSeq: 9, holdsPull: true)
    let environment = try AppEnvironment(mode: .test, transport: transport, keyStore: InMemoryAPIKeyStore(fakeAPIKey))
    let (model, _, _) = try makeModel(environment: environment)
    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()
    try await environment.store.setLastPulledSeq(7)
    let sync = try #require(environment.sync)

    let run = Task { await sync.syncNow() }
    #expect(await waitUntil { await transport.pullIsHeld })
    model.keyText = otherFakeAPIKey
    await model.saveKey()
    await transport.releasePull()
    _ = await run.value

    #expect(try await environment.store.lastPulledSeq() == 0)
  }
}
