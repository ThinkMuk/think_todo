import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 키는 모두 "test-key"다. 진짜 키체인·네트워크는 쓰지 않는다(`InMemoryAPIKeyStore`와 `FakeFeedFetcher`).
@MainActor
@Suite struct JobsModelTests {
  private let stale = JobsModel.staleInterval
  /// 틀린 키 쪽 요청을 가르려고 쓰는 지어낸 값.
  private static let wrongKey = "wrong-key-not-real"

  // 시각들(모두 KST 2026-12-02 기준).
  private var todayOpen: Double { feedNow.timeIntervalSince1970 - 3600 }  // 09:00
  private var yesterdayOpen: Double { feedKSTMidnight - 12 * 3600 }  // 어제 12:00
  private var twoDaysAgoOpen: Double { feedKSTMidnight - 36 * 3600 }  // 그제 12:00
  private var oldOpen: Double { feedKSTMidnight - 4 * 86_400 + 12 * 3600 }  // 나흘 전

  private func body(_ opens: [Double]) -> Data {
    FeedFixtures.saraminBody(
      opens.enumerated().map { FeedFixtures.saraminJob($0.offset + 1, opens: $0.element) })
  }

  private func postings(_ opens: [Double]) throws -> [JobPosting] {
    try SaraminAPI.parse(body(opens))
  }

  private func makeModel(
    _ fetcher: FakeFeedFetcher, _ folder: FeedTestFolder, key: String? = "test-key", now: Date = feedNow
  ) -> JobsModel {
    JobsModel(fetcher: fetcher, keyStore: InMemoryAPIKeyStore(key), cache: folder.cache, now: now)
  }

  private func cacheJobs(_ folder: FeedTestFolder, _ opens: [Double], at savedAt: Date) throws {
    folder.cache.save(try postings(opens), as: FeedCache.Name.saramin, at: savedAt)
  }

  // MARK: 시작

  @Test func startsLoadingWithoutCache() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()
    let model = makeModel(fetcher, folder)

    #expect(model.status == .loading)
    #expect(model.groups.isEmpty)
    #expect(await fetcher.requests.isEmpty)
  }

  @Test func initShowsTheCachedListGroupedByDay() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen, yesterdayOpen, oldOpen], at: feedNow)
    let fetcher = FakeFeedFetcher()

    let model = makeModel(fetcher, folder)

    #expect(model.status == .loaded)
    #expect(model.groups.map(\.label) == ["오늘 시작", "어제"])
    #expect(model.groups.flatMap(\.postings).count == 2)
    #expect(model.state.fetchedAt == feedNow)
    #expect(await fetcher.requests.isEmpty)
  }

  // MARK: 키

  @Test func noKeyMeansNoRequestAndHidesTheCachedList() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen], at: feedNow)
    let fetcher = FakeFeedFetcher()
    let model = makeModel(fetcher, folder, key: nil)

    await model.refresh(now: feedNow)
    #expect(model.status == .noKey)
    #expect(model.groups.isEmpty)
    #expect(model.state.isLoading == false)

    await model.refreshIfStale(now: feedNow.addingTimeInterval(stale * 3))
    #expect(model.status == .noKey)
    #expect(await fetcher.requests.isEmpty)
  }

  @Test func blankKeyCountsAsNoKey() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()
    let model = makeModel(fetcher, folder, key: "  \n ")

    await model.refresh(now: feedNow)

    #expect(model.status == .noKey)
    #expect(await fetcher.requests.isEmpty)
  }

  @Test func savingTheKeyLaterLetsTheNextRefreshThrough() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen]))
    let keyStore = InMemoryAPIKeyStore()
    let model = JobsModel(fetcher: fetcher, keyStore: keyStore, cache: folder.cache, now: feedNow)
    await model.refresh(now: feedNow)
    #expect(model.status == .noKey)

    await keyStore.save("test-key")
    await model.refresh(now: feedNow.addingTimeInterval(60))

    #expect(model.status == .loaded)
    #expect(await fetcher.requests.count == 1)
  }

  @Test func badKeyHidesTheCachedListAndRecoversWhenTheKeyWorks() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen], at: feedNow.addingTimeInterval(-60))
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: 1))
    let model = makeModel(fetcher, folder)
    #expect(model.status == .loaded)

    await model.refresh(now: feedNow)
    #expect(model.status == .badKey)
    #expect(model.groups.isEmpty)

    // code 2도 같다.
    await fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: 2))
    await model.refresh(now: feedNow.addingTimeInterval(10))
    #expect(model.status == .badKey)

    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen, yesterdayOpen]))
    await model.refresh(now: feedNow.addingTimeInterval(20))
    #expect(model.status == .loaded)
    #expect(model.groups.map(\.label) == ["오늘 시작", "어제"])
  }

  @Test func networkFailureAfterBadKeyKeepsTheBadKeyMarkAndHidesTheList() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen], at: feedNow.addingTimeInterval(-60))
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: 1))
    let model = makeModel(fetcher, folder)
    await model.refresh(now: feedNow)
    #expect(model.status == .badKey)

    // 받기 오류도, 해석할 수 없는 답도 키가 틀렸다는 표시를 지우지 못한다.
    await fetcher.fail(SaraminAPI.endpoint, with: URLError(.notConnectedToInternet))
    await model.refresh(now: feedNow.addingTimeInterval(10))
    #expect(model.status == .badKey)
    #expect(model.groups.isEmpty)

    await fetcher.reply(SaraminAPI.endpoint, data: Data("<html>점검 중</html>".utf8))
    await model.refresh(now: feedNow.addingTimeInterval(20))
    #expect(model.status == .badKey)
    #expect(model.groups.isEmpty)

    // 키가 통하면 풀린다.
    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen]))
    await model.refresh(now: feedNow.addingTimeInterval(30))
    #expect(model.status == .loaded)
  }

  @Test func freshCacheWithoutKeyStaysHiddenAndSendsNothing() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen], at: feedNow)
    let fetcher = FakeFeedFetcher()
    let model = makeModel(fetcher, folder, key: nil)

    // 캐시가 신선해서 받을 일은 없지만, 키가 없으면 지난 목록을 보이지 않는다.
    await model.refreshIfStale(now: feedNow.addingTimeInterval(60))

    #expect(model.status == .noKey)
    #expect(model.groups.isEmpty)
    #expect(await fetcher.requests.isEmpty)
  }

  @Test func noKeyMarkClearsWhenAKeyAppearsEvenIfTheCacheIsFresh() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen], at: feedNow)
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen]))
    let keyStore = InMemoryAPIKeyStore()
    let model = JobsModel(fetcher: fetcher, keyStore: keyStore, cache: folder.cache, now: feedNow)
    await model.refreshIfStale(now: feedNow.addingTimeInterval(60))
    #expect(model.status == .noKey)

    // 키 읽기가 한 번 비었던 것(또는 밖에서 키가 생긴 것)이 6시간 동안 "키 없음"으로 남지 않는다.
    await keyStore.save("test-key")
    await model.refreshIfStale(now: feedNow.addingTimeInterval(120))

    #expect(model.status == .loaded)
    #expect(await fetcher.requests.count == 1)
  }

  @Test func newKeyDoesNotInheritTheBadKeyMarkWhenItsFirstFetchFails() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen], at: feedNow.addingTimeInterval(-60))
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: 1))
    let model = makeModel(fetcher, folder)
    await model.refresh(now: feedNow)
    #expect(model.status == .badKey)

    // 새 키는 아직 아무도 확인하지 않았다: 받기가 실패해도 "키가 맞지 않아요"라고 하지 않는다.
    await fetcher.fail(SaraminAPI.endpoint, with: URLError(.notConnectedToInternet))
    await model.keyChanged(now: feedNow.addingTimeInterval(10))

    #expect(model.status == .staleFailed)
  }

  @Test func freshCacheWithKeyIsStillShownWithoutRequest() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen], at: feedNow)
    let fetcher = FakeFeedFetcher()
    let model = makeModel(fetcher, folder)

    await model.refreshIfStale(now: feedNow.addingTimeInterval(60))

    #expect(model.status == .loaded)
    #expect(model.groups.map(\.label) == ["오늘 시작"])
    #expect(await fetcher.requests.isEmpty)
  }

  // MARK: 키가 바뀜

  @Test func keyClearedWhileLoadingEndsAsNoKeyAndTheLateAnswerIsDropped() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen]))
    await fetcher.hold(SaraminAPI.endpoint)
    let keyStore = InMemoryAPIKeyStore("test-key")
    let model = JobsModel(fetcher: fetcher, keyStore: keyStore, cache: folder.cache, now: feedNow)

    let late = Task { await model.refresh(now: feedNow) }
    #expect(await fetcher.waitForRequests(1))
    await keyStore.save(nil)
    await model.keyChanged(now: feedNow.addingTimeInterval(1))
    #expect(model.status == .noKey)
    #expect(model.state.isLoading == false)

    // 지운 키로 보낸 요청의 답이 뒤늦게 와도 목록은 숨긴 채이고 캐시에 저장하지 않는다.
    await fetcher.release(SaraminAPI.endpoint)
    await late.value

    #expect(model.status == .noKey)
    #expect(model.groups.isEmpty)
    #expect(model.state.isLoading == false)
    #expect(model.state.value == nil)
    #expect(folder.fileNames().isEmpty)
    #expect(await fetcher.requests.count == 1)
  }

  @Test func rightKeySavedWhileTheWrongKeyIsPendingEndsLoadedNotBadKey() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = KeyedSaraminFetcher()
    await fetcher.reply(key: Self.wrongKey, data: FeedFixtures.saraminError(code: 1))
    await fetcher.reply(key: "test-key", data: body([todayOpen, yesterdayOpen]))
    await fetcher.hold(key: Self.wrongKey)
    let keyStore = InMemoryAPIKeyStore(Self.wrongKey)
    let model = JobsModel(fetcher: fetcher, keyStore: keyStore, cache: folder.cache, now: feedNow)

    let late = Task { await model.refresh(now: feedNow) }
    #expect(await fetcher.waitForRequests(1))
    await keyStore.save("test-key")
    await model.keyChanged(now: feedNow.addingTimeInterval(1))
    #expect(model.status == .loaded)
    #expect(model.groups.map(\.label) == ["오늘 시작", "어제"])

    // 틀린 키의 답(code 1)이 뒤늦게 와도 지금 상태를 바꾸지 못한다.
    await fetcher.release(key: Self.wrongKey)
    await late.value

    #expect(model.status == .loaded)
    #expect(model.groups.map(\.label) == ["오늘 시작", "어제"])
    #expect(model.state.isLoading == false)
    #expect(model.state.refreshFailed == false)
    #expect(await fetcher.requestedKeys == [Self.wrongKey, "test-key"])
    let cached: (value: [JobPosting], savedAt: Date)? = folder.cache.load(FeedCache.Name.saramin)
    #expect(try #require(cached).savedAt == feedNow.addingTimeInterval(1))
  }

  @Test func lateAnswerOfTheOldKeyDoesNotEndTheNewRequestsLoading() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = KeyedSaraminFetcher()
    await fetcher.reply(key: Self.wrongKey, data: FeedFixtures.saraminError(code: 1))
    await fetcher.reply(key: "test-key", data: body([todayOpen]))
    await fetcher.hold(key: Self.wrongKey)
    await fetcher.hold(key: "test-key")
    let keyStore = InMemoryAPIKeyStore(Self.wrongKey)
    let model = JobsModel(fetcher: fetcher, keyStore: keyStore, cache: folder.cache, now: feedNow)

    let old = Task { await model.refresh(now: feedNow) }
    #expect(await fetcher.waitForRequests(1))
    await keyStore.save("test-key")
    let new = Task { await model.keyChanged(now: feedNow.addingTimeInterval(1)) }
    #expect(await fetcher.waitForRequests(2))

    // 옛 요청이 먼저 끝나도 새 요청은 아직 받는 중이다.
    await fetcher.release(key: Self.wrongKey)
    await old.value
    #expect(model.state.isLoading)
    #expect(model.status == .loading)

    await fetcher.release(key: "test-key")
    await new.value
    #expect(model.state.isLoading == false)
    #expect(model.status == .loaded)
  }

  // MARK: 받기

  @Test func successSendsTheKeyGroupsTheListAndSavesIt() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(
      SaraminAPI.endpoint, data: body([yesterdayOpen, todayOpen, twoDaysAgoOpen, oldOpen]))
    let model = makeModel(fetcher, folder)

    await model.refresh(now: feedNow)

    #expect(model.status == .loaded)
    #expect(model.groups.map(\.label) == ["오늘 시작", "어제", "그제"])
    #expect(model.state.fetchedAt == feedNow)
    #expect(model.state.isLoading == false)
    #expect(model.state.refreshFailed == false)

    let requests = await fetcher.requests
    #expect(requests.count == 1)
    let query = try #require(requests.first?.url?.query)
    #expect(query.contains("access-key=test-key"))
    #expect(query.contains("count=100"))

    #expect(folder.fileNames() == ["saramin.json"])
    let cached: (value: [JobPosting], savedAt: Date)? = folder.cache.load(FeedCache.Name.saramin)
    let result = try #require(cached)
    #expect(result.value.count == 4)
    #expect(result.savedAt == feedNow)
  }

  @Test func keyIsTrimmedBeforeUse() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen]))
    let model = makeModel(fetcher, folder, key: "  test-key\n")

    await model.refresh(now: feedNow)

    let requests = await fetcher.requests
    let query = try #require(requests.first?.url?.query)
    #expect(query.hasPrefix("access-key=test-key&"))
  }

  @Test func onlyOldPostingsIsEmpty() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([oldOpen, oldOpen - 86_400]))
    let model = makeModel(fetcher, folder)

    await model.refresh(now: feedNow)

    #expect(model.status == .empty)
    #expect(model.groups.isEmpty)
    #expect(model.state.fetchedAt == feedNow)
  }

  @Test func noPostingsAtAllIsEmptyAndStillSaved() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([]))
    let model = makeModel(fetcher, folder)

    await model.refresh(now: feedNow)

    #expect(model.status == .empty)
    #expect(folder.fileNames() == ["saramin.json"])
  }

  @Test func failureWithoutCacheIsFailed() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()
    await fetcher.fail(SaraminAPI.endpoint, with: URLError(.notConnectedToInternet))
    let model = makeModel(fetcher, folder)

    await model.refresh(now: feedNow)

    #expect(model.status == .failed)
    #expect(model.groups.isEmpty)
    #expect(folder.fileNames().isEmpty)
  }

  @Test func failureWithCacheKeepsTheListAsStaleFailed() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let before = feedNow.addingTimeInterval(-7200)
    try cacheJobs(folder, [todayOpen, yesterdayOpen], at: before)
    let fetcher = FakeFeedFetcher()
    await fetcher.fail(SaraminAPI.endpoint, with: URLError(.timedOut))
    let model = makeModel(fetcher, folder)

    await model.refresh(now: feedNow)

    #expect(model.status == .staleFailed)
    #expect(model.groups.map(\.label) == ["오늘 시작", "어제"])
    #expect(model.state.fetchedAt == before)
    let cached: (value: [JobPosting], savedAt: Date)? = folder.cache.load(FeedCache.Name.saramin)
    #expect(try #require(cached).savedAt == before)
  }

  @Test func otherCodesAndGarbageAreFailures() async {
    for reply in [FeedFixtures.saraminError(code: 9), Data("<html>점검 중</html>".utf8), Data()] {
      let folder = FeedTestFolder()
      defer { folder.remove() }
      let fetcher = FakeFeedFetcher()
      await fetcher.reply(SaraminAPI.endpoint, data: reply)
      let model = makeModel(fetcher, folder)

      await model.refresh(now: feedNow)

      #expect(model.status == .failed)
      #expect(folder.fileNames().isEmpty)
    }
  }

  @Test func successAfterFailureClearsTheFailureMark() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.fail(SaraminAPI.endpoint, with: URLError(.timedOut))
    let model = makeModel(fetcher, folder)
    await model.refresh(now: feedNow)
    #expect(model.status == .failed)

    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen]))
    await model.refresh(now: feedNow.addingTimeInterval(60))

    #expect(model.status == .loaded)
    #expect(model.state.refreshFailed == false)
  }

  @Test func loadingIsShownWhileTheRequestIsPending() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen]))
    await fetcher.hold(SaraminAPI.endpoint)
    let model = makeModel(fetcher, folder)

    let task = Task { await model.refresh(now: feedNow) }
    #expect(await fetcher.waitForRequests(1))
    #expect(model.status == .loading)
    #expect(model.state.isLoading)

    // 이미 받는 중이면 또 보내지 않는다.
    await model.refresh(now: feedNow)
    #expect(await fetcher.requests.count == 1)

    await fetcher.release(SaraminAPI.endpoint)
    await task.value
    #expect(model.status == .loaded)
  }

  @Test func cachedListStaysVisibleWhileRefreshing() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen], at: feedNow.addingTimeInterval(-7200))
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen, yesterdayOpen]))
    await fetcher.hold(SaraminAPI.endpoint)
    let model = makeModel(fetcher, folder)

    let task = Task { await model.refresh(now: feedNow) }
    #expect(await fetcher.waitForRequests(1))
    #expect(model.status == .loaded)
    #expect(model.groups.map(\.label) == ["오늘 시작"])

    await fetcher.release(SaraminAPI.endpoint)
    await task.value
    #expect(model.groups.map(\.label) == ["오늘 시작", "어제"])
  }

  // MARK: 6시간

  @Test func refreshIfStaleWaitsMoreThanSixHours() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen], at: feedNow)
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen]))
    let model = makeModel(fetcher, folder)
    #expect(stale == 6 * 3600)

    await model.refreshIfStale(now: feedNow.addingTimeInterval(stale))  // 딱 6시간: 아직 신선하다
    #expect(await fetcher.requests.isEmpty)

    await model.refreshIfStale(now: feedNow.addingTimeInterval(stale + 1))
    #expect(await fetcher.requests.count == 1)
    #expect(model.state.fetchedAt == feedNow.addingTimeInterval(stale + 1))
  }

  @Test func refreshIfStaleFetchesWhenNothingWasEverFetched() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen]))
    let model = makeModel(fetcher, folder)

    await model.refreshIfStale(now: feedNow)

    #expect(model.status == .loaded)
  }

  @Test func refreshIfStaleOnlyRegroupsWhenTheDayChangesWithoutRequest() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let saved = Date(timeIntervalSince1970: feedKSTMidnight + 23 * 3600)  // 23:00 KST
    let opened = feedKSTMidnight + 22 * 3600  // 22:00 KST: 그날 올라온 공고
    try cacheJobs(folder, [opened], at: saved)
    let fetcher = FakeFeedFetcher()
    let model = makeModel(fetcher, folder, now: saved.addingTimeInterval(600))
    #expect(model.groups.map(\.label) == ["오늘 시작"])

    // 자정(KST)을 넘겼지만 6시간은 안 지났다. 요청 없이 묶음의 이름만 바뀐다.
    await model.refreshIfStale(now: saved.addingTimeInterval(3600 + 600))

    #expect(model.groups.map(\.label) == ["어제"])
    #expect(await fetcher.requests.isEmpty)
  }

  // MARK: 한도

  @Test func quotaKeepsTheListAndStopsAutomaticCallsForTheRestOfTheKSTDay() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let saved = Date(timeIntervalSince1970: feedKSTMidnight + 23 * 3600)  // 23:00 KST
    let opened = feedKSTMidnight + 22 * 3600
    try cacheJobs(folder, [opened], at: saved)
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: 4))
    let model = makeModel(fetcher, folder, now: saved)

    await model.refresh(now: saved.addingTimeInterval(1800))  // 23:30
    #expect(model.status == .quotaExceeded)
    #expect(model.groups.map(\.label) == ["오늘 시작"])  // 목록은 그대로 둔다
    #expect(model.state.fetchedAt == saved)
    #expect(await fetcher.requests.count == 1)

    // 같은 KST 날짜에는 자동으로 부르지 않는다.
    await model.refreshIfStale(now: saved.addingTimeInterval(2700))  // 23:45
    #expect(await fetcher.requests.count == 1)
    #expect(model.status == .quotaExceeded)

    // 새로고침 단추(`refresh`)는 언제나 부른다. 아직 한도면 그대로다.
    await model.refresh(now: saved.addingTimeInterval(2700))
    #expect(await fetcher.requests.count == 2)
    #expect(model.status == .quotaExceeded)

    // 00:30 KST(다음 날)는 같은 UTC 날이다. KST 날짜가 바뀌었으니 다시 부른다. 6시간은 안 지났어도 부른다.
    await fetcher.reply(SaraminAPI.endpoint, data: body([opened]))
    await model.refreshIfStale(now: saved.addingTimeInterval(5400))
    #expect(await fetcher.requests.count == 3)
    #expect(model.status == .loaded)
    #expect(model.groups.map(\.label) == ["어제"])
  }

  @Test func successAfterQuotaClearsTheQuotaStop() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: 4))
    let model = makeModel(fetcher, folder)
    await model.refresh(now: feedNow)
    #expect(model.status == .quotaExceeded)
    #expect(model.groups.isEmpty)

    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen]))
    await model.refresh(now: feedNow.addingTimeInterval(60))
    #expect(model.status == .loaded)

    // 한도 멈춤이 풀렸으니 6시간 규칙만 따른다.
    await model.refreshIfStale(now: feedNow.addingTimeInterval(60 + stale + 1))
    #expect(await fetcher.requests.count == 3)
  }

  // MARK: 키가 새지 않음

  @Test func errorValuesCarryingTheKeyNeverReachStatusTextOrFiles() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try cacheJobs(folder, [todayOpen], at: feedNow.addingTimeInterval(-7200))
    let leaking = URL(string: "https://oapi.saramin.co.kr/job-search?access-key=test-key&job_mid_cd=2")!
    let error = URLError(
      .notConnectedToInternet,
      userInfo: [
        NSURLErrorFailingURLErrorKey: leaking, NSURLErrorFailingURLStringErrorKey: leaking.absoluteString,
        NSLocalizedDescriptionKey: leaking.absoluteString,
      ])
    let fetcher = FakeFeedFetcher()
    await fetcher.fail(SaraminAPI.endpoint, with: error)
    let model = makeModel(fetcher, folder)

    await model.refresh(now: feedNow)

    #expect(model.status == .staleFailed)
    expectNoKey(in: model, folder: folder)
  }

  @Test func successfulFetchNeverLeaksTheKeyEither() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(SaraminAPI.endpoint, data: body([todayOpen, yesterdayOpen]))
    let model = makeModel(fetcher, folder)

    await model.refresh(now: feedNow)

    #expect(model.status == .loaded)
    expectNoKey(in: model, folder: folder)
  }

  @Test func keyFailureAndQuotaPathsNeverLeakTheKey() async throws {
    for code in [1, 4, 9] {
      let folder = FeedTestFolder()
      defer { folder.remove() }
      let fetcher = FakeFeedFetcher()
      await fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: code))
      let model = makeModel(fetcher, folder)

      await model.refresh(now: feedNow)

      expectNoKey(in: model, folder: folder)
    }
  }

  private func expectNoKey(in model: JobsModel, folder: FeedTestFolder) {
    let texts = [
      String(describing: model.status), String(reflecting: model.status),
      String(describing: model), String(reflecting: model),
      String(describing: model.state), String(describing: model.groups),
    ]
    for text in texts { #expect(!text.contains("test-key")) }
    var dumped = ""
    dump(model, to: &dumped)
    #expect(!dumped.contains("test-key"))
    #expect(!dumped.contains("access-key"))
    #expect(!folder.allText().contains("test-key"))
    #expect(!folder.allText().contains("access-key"))
    for name in folder.fileNames() { #expect(!name.contains("test-key")) }
  }
}

/// 사람인 요청을 접근 키별로 답하는 가짜. `hold`한 키의 요청은 `release`할 때까지 답을 미룬다.
/// 키가 바뀐 사이에 옛 키의 요청과 새 키의 요청이 서로 다른 답을 받는 순서를 보려고 쓴다(`FakeFeedFetcher`는 질의를 떼고 주소로만 가른다).
private actor KeyedSaraminFetcher: FeedFetching {
  private var replies: [String: Data] = [:]
  private var held: Set<String> = []
  private var waiting: [String: [CheckedContinuation<Void, Never>]] = [:]
  private(set) var requestedKeys: [String] = []

  func reply(key: String, data: Data) { replies[key] = data }

  func hold(key: String) { held.insert(key) }

  func release(key: String) {
    held.remove(key)
    for continuation in waiting.removeValue(forKey: key) ?? [] { continuation.resume() }
  }

  /// 요청이 `count`건 이상 들어올 때까지 기다린다. 5초 안에 안 오면 false.
  func waitForRequests(_ count: Int) async -> Bool {
    for _ in 0..<1000 {
      if requestedKeys.count >= count { return true }
      try? await Task.sleep(for: .milliseconds(5))
    }
    return requestedKeys.count >= count
  }

  func data(for request: URLRequest) async throws -> Data {
    let key =
      request.url
      .flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
      .queryItems?.first { $0.name == "access-key" }?.value ?? ""
    requestedKeys.append(key)
    if held.contains(key) {
      await withCheckedContinuation { waiting[key, default: []].append($0) }
    }
    guard let data = replies[key] else { throw URLError(.fileDoesNotExist) }
    return data
  }
}
