#if os(macOS)
  import Foundation
  import Testing
  import ThinkTodoCore

  @testable import ThinkTodo

  /// 설정 화면의 사람인 키. 키는 모두 지어낸 값이고, 키 보관소는 메모리 것(실제 키체인 아님), 네트워크는 가짜다.
  @MainActor
  @Suite struct SaraminKeyModelTests {
    private let key = "test-key-not-real"

    /// 저장해도 쓰지 못하는 보관소(키체인이 막힌 때를 흉내 낸다).
    private actor DroppingKeyStore: APIKeyStore {
      func load() async -> String? { nil }
      func save(_ key: String?) async {}
    }

    @MainActor
    private final class Counter {
      var count = 0
    }

    private struct Rig {
      let model: SaraminKeyModel
      let store: InMemoryAPIKeyStore
      let fetcher: FakeFeedFetcher
      let changes: Counter
    }

    private func rig(stored: String? = nil) -> Rig {
      let store = InMemoryAPIKeyStore(stored)
      let fetcher = FakeFeedFetcher()
      let model = SaraminKeyModel(keyStore: store, fetcher: fetcher)
      model.now = { feedNow }
      let changes = Counter()
      model.onKeyChange = { changes.count += 1 }
      return Rig(model: model, store: store, fetcher: fetcher, changes: changes)
    }

    // MARK: 저장·지우기

    @Test func savingStoresTheTrimmedKeyAndClearsTheInput() async {
      let rig = rig()
      rig.model.keyText = "  \(key)\n"

      await rig.model.save()

      #expect(await rig.store.load() == key)
      #expect(rig.model.keyText == "")
      #expect(rig.model.hasKey)
      #expect(rig.changes.count == 1)
      #expect(rig.model.message == nil)
    }

    @Test func emptyInputSavesNothing() async {
      let rig = rig(stored: key)
      rig.model.keyText = "   "

      await rig.model.save()

      #expect(await rig.store.load() == key)
      #expect(rig.changes.count == 0)
      #expect(!rig.model.keyTextIsEdited)
    }

    @Test func savingANewKeyReplacesTheOldOne() async {
      let rig = rig(stored: "test-old-key-not-real")
      rig.model.keyText = key

      await rig.model.save()

      #expect(await rig.store.load() == key)
    }

    @Test func clearingRemovesTheStoredKeyAndTheInput() async {
      let rig = rig(stored: key)
      await rig.model.refresh()
      #expect(rig.model.hasKey)
      rig.model.keyText = "입력 중"

      await rig.model.clear()

      #expect(await rig.store.load() == nil)
      #expect(!rig.model.hasKey)
      #expect(rig.model.keyText == "")
      #expect(rig.changes.count == 1)
    }

    @Test func refreshReadsTheStore() async {
      let rig = rig(stored: key)
      #expect(!rig.model.hasKey)

      await rig.model.refresh()

      #expect(rig.model.hasKey)
    }

    /// 보관소가 키를 받지 않으면: 저장됐다고 보이지 않고, 입력은 남고, 알린다. 채용 칸도 새로 받지 않는다.
    @Test func aStoreThatDropsTheKeyKeepsTheInputAndSaysSo() async {
      let model = SaraminKeyModel(keyStore: DroppingKeyStore(), fetcher: FakeFeedFetcher())
      let changes = Counter()
      model.onKeyChange = { changes.count += 1 }
      model.keyText = key

      await model.save()

      #expect(model.keyText == key)
      #expect(!model.hasKey)
      #expect(model.message == SaraminKeyModel.notStoredMessage)
      #expect(changes.count == 0)
    }

    // MARK: 연결 확인

    private func checkOutcome(
      reply: Result<Data, any Error>, typed: String = "test-key-not-real"
    ) async -> String? {
      let rig = rig()
      switch reply {
      case .success(let data): await rig.fetcher.reply(SaraminAPI.endpoint, data: data)
      case .failure(let error): await rig.fetcher.fail(SaraminAPI.endpoint, with: error)
      }
      rig.model.keyText = typed
      await rig.model.check()
      return rig.model.message
    }

    @Test func connectedMessage() async {
      let body = FeedFixtures.saraminBody([FeedFixtures.saraminJob(1, opens: feedNow.timeIntervalSince1970)])
      #expect(await checkOutcome(reply: .success(body)) == "연결됐어요")
    }

    @Test func badKeyMessage() async {
      #expect(await checkOutcome(reply: .success(FeedFixtures.saraminError(code: 1))) == "키가 맞지 않아요")
      #expect(await checkOutcome(reply: .success(FeedFixtures.saraminError(code: 2))) == "키가 맞지 않아요")
    }

    @Test func quotaMessage() async {
      #expect(await checkOutcome(reply: .success(FeedFixtures.saraminError(code: 4))) == "오늘 요청 한도를 다 썼어요")
    }

    @Test func failedMessage() async {
      #expect(await checkOutcome(reply: .failure(URLError(.notConnectedToInternet))) == "확인하지 못했어요")
      #expect(await checkOutcome(reply: .success(Data("not json".utf8))) == "확인하지 못했어요")
    }

    /// 입력 중인 키를 저장 전에 확인한다. 확인만으로는 저장하지 않는다.
    @Test func checkingATypedKeyUsesItAndDoesNotSaveIt() async throws {
      let rig = rig()
      await rig.fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminBody([]))
      rig.model.keyText = key

      await rig.model.check()

      let query = try #require(await rig.fetcher.requests.first?.url?.query)
      #expect(query.hasPrefix("access-key=\(key)&"))
      #expect(await rig.store.load() == nil)
      #expect(rig.model.keyText == key)
      #expect(rig.changes.count == 0)
    }

    @Test func checkingWithNothingTypedUsesTheStoredKey() async throws {
      let rig = rig(stored: key)
      await rig.fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminBody([]))

      await rig.model.check()

      let query = try #require(await rig.fetcher.requests.first?.url?.query)
      #expect(query.hasPrefix("access-key=\(key)&"))
      #expect(rig.model.message == "연결됐어요")
    }

    /// 키가 어디에도 없으면 요청 없이 "맞지 않아요".
    @Test func checkingWithNoKeyAtAllSendsNothing() async {
      let rig = rig()

      await rig.model.check()

      #expect(rig.model.message == "키가 맞지 않아요")
      #expect(await rig.fetcher.requests.isEmpty)
    }

    /// 확인하는 사이 키를 지웠다면 옛 키의 결과라 보이지 않는다.
    @Test func resultOfAKeyThatChangedMeanwhileIsDropped() async {
      let rig = rig(stored: key)
      await rig.fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminBody([]))
      await rig.fetcher.hold(SaraminAPI.endpoint)

      let checking = Task { await rig.model.check() }
      #expect(await rig.fetcher.waitForRequests(1))
      await rig.model.clear()
      await rig.fetcher.release(SaraminAPI.endpoint)
      await checking.value

      #expect(rig.model.message == nil)
      #expect(!rig.model.isChecking)
    }

    // MARK: 키가 새지 않는다

    @Test func messagesNeverCarryTheKey() {
      for result in [SaraminCheckResult.connected, .badKey, .quotaExceeded, .failed] {
        #expect(!SaraminKeyModel.message(for: result).contains(key))
      }
      #expect(!SaraminKeyModel.notStoredMessage.contains(key))
      #expect(!SaraminKeyModel.notClearedMessage.contains(key))
    }

    @Test func dumpingTheModelDoesNotShowTheTypedKey() {
      let rig = rig()
      rig.model.keyText = key

      var dumped = ""
      dump(rig.model, to: &dumped)

      #expect(!dumped.contains(key))
      #expect(!String(describing: rig.model).contains(key))
    }

    /// 저장하고 채용 칸이 한 번 받은 뒤에도 키는 캐시 폴더와 설정 묶음에 남지 않는다(보관소에만 있다).
    @Test func savedKeyStaysOutOfTheCacheFolderAndDefaults() async throws {
      let fetcher = FakeFeedFetcher()
      let posting = FeedFixtures.saraminJob(1, opens: feedNow.timeIntervalSince1970)
      await fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminBody([posting]))
      let folder = FeedTestFolder()
      defer { folder.remove() }
      let store = InMemoryAPIKeyStore()
      let dependencies = testFeedDependencies(fetcher: fetcher, keyStore: store, folder: folder)
      let environment = try AppEnvironment(mode: .test, feeds: dependencies)
      let scheduler = SyncScheduler(connection: EnvironmentSyncConnection(environment))
      let screens = AppScreens(environment: environment, scheduler: scheduler, now: { AXBoard.today }, clock: { feedNow })

      screens.settings.saramin.keyText = key
      await screens.settings.saramin.save()

      // 저장이 채용 칸을 한 번 받게 했고, 그 목록이 캐시 폴더에 쓰였다.
      #expect(await fetcher.requestCount(for: SaraminAPI.endpoint) == 1)
      #expect(!folder.fileNames().isEmpty)
      #expect(!folder.allText().contains(key))
      let defaultsText = dependencies.defaults.dictionaryRepresentation().description
      #expect(!defaultsText.contains(key))
      #expect(await store.load() == key)
    }
  }
#endif
