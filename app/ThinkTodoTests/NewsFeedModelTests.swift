import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@MainActor
@Suite struct NewsFeedModelTests {
  private let stale = NewsFeedModel.staleInterval

  private func serveHackerNews(_ fetcher: FakeFeedFetcher, ids: [Int]) async {
    await fetcher.reply(HackerNewsFeed.topStoriesURL, data: FeedFixtures.hnTopStories(ids))
    for id in ids { await fetcher.reply(FeedFixtures.hnURL(id), data: FeedFixtures.hnItem(id)) }
  }

  private func savedItems(_ ids: [Int]) -> [FeedItem] {
    ids.map { FeedItem(id: String($0), title: "저장해 둔 글 \($0)", url: URL(string: "https://example.com/c/\($0)")!) }
  }

  // MARK: 시작

  @Test func startsLoadingWithNothingWhenThereIsNoCache() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    #expect(model.status == .loading)
    #expect(model.items.isEmpty)
    #expect(await fetcher.requests.isEmpty)
  }

  @Test func initReadsTheCacheWithoutAnyRequest() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    folder.cache.save(savedItems([5, 6]), as: FeedCache.Name.hackerNews, at: feedNow)
    let fetcher = FakeFeedFetcher()

    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    #expect(model.items == savedItems([5, 6]))
    #expect(model.state.fetchedAt == feedNow)
    #expect(model.status == .loaded)
    #expect(await fetcher.requests.isEmpty)
  }

  @Test func eachSourceReadsItsOwnCacheFile() {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    folder.cache.save(savedItems([1]), as: FeedCache.Name.hackerNews, at: feedNow)

    let geek = NewsFeedModel(source: .geekNews, fetcher: FakeFeedFetcher(), cache: folder.cache)

    #expect(geek.items.isEmpty)
    #expect(geek.status == .loading)
  }

  // MARK: Hacker News

  @Test func hackerNewsFetchesTopStoriesThenEachItemAndSaves() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveHackerNews(fetcher, ids: [103, 101, 102])
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    #expect(model.status == .loaded)
    #expect(model.items.map(\.id) == ["103", "101", "102"])
    #expect(model.state.fetchedAt == feedNow)
    #expect(model.state.isLoading == false)
    #expect(model.state.refreshFailed == false)
    #expect(await fetcher.requests.count == 4)
    #expect(await fetcher.requestCount(for: HackerNewsFeed.topStoriesURL) == 1)

    let cached: (value: [FeedItem], savedAt: Date)? = folder.cache.load(FeedCache.Name.hackerNews)
    let result = try #require(cached)
    #expect(result.value == model.items)
    #expect(result.savedAt == feedNow)
  }

  @Test func hackerNewsKeepsListOrderWhenAnswersArriveOutOfOrder() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveHackerNews(fetcher, ids: [101, 102, 103])
    // 첫 글의 답을 붙들어 두면 나머지가 먼저 끝난다. 정렬이 없으면 순서가 뒤바뀐다.
    await fetcher.hold(FeedFixtures.hnURL(101))
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    let task = Task { await model.refresh(now: feedNow) }
    #expect(await fetcher.waitForRequests(4))
    // 진행 중이고 보여 줄 것이 아직 없다.
    #expect(model.status == .loading)
    #expect(model.state.isLoading)

    await fetcher.release(FeedFixtures.hnURL(101))
    await task.value

    #expect(model.items.map(\.id) == ["101", "102", "103"])
    #expect(model.status == .loaded)
  }

  @Test func hackerNewsDropsStoriesItCannotRead() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveHackerNews(fetcher, ids: [101, 102, 103])
    await fetcher.reply(FeedFixtures.hnURL(102), text: "null")
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    #expect(model.items.map(\.id) == ["101", "103"])
    #expect(model.status == .loaded)
  }

  @Test func hackerNewsFailureOfOneItemKeepsTheSavedList() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let before = feedNow.addingTimeInterval(-3600)
    folder.cache.save(savedItems([5, 6]), as: FeedCache.Name.hackerNews, at: before)
    let fetcher = FakeFeedFetcher()
    await serveHackerNews(fetcher, ids: [101, 102])
    await fetcher.fail(FeedFixtures.hnURL(102), with: URLError(.timedOut))
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    #expect(model.status == .staleFailed)
    #expect(model.items == savedItems([5, 6]))
    #expect(model.state.refreshFailed)
    #expect(model.state.isLoading == false)
    #expect(model.state.fetchedAt == before)
    // 캐시는 그대로다.
    let cached: (value: [FeedItem], savedAt: Date)? = folder.cache.load(FeedCache.Name.hackerNews)
    let result = try #require(cached)
    #expect(result.value == savedItems([5, 6]))
    #expect(result.savedAt == before)
  }

  @Test func hackerNewsFailureWithoutCacheIsFailed() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()
    await fetcher.fail(HackerNewsFeed.topStoriesURL, with: URLError(.notConnectedToInternet))
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    #expect(model.status == .failed)
    #expect(model.items.isEmpty)
    #expect(folder.fileNames().isEmpty)
  }

  @Test func hackerNewsTopStoriesInWrongShapeIsFailed() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(HackerNewsFeed.topStoriesURL, text: "<html>점검 중</html>")
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    #expect(model.status == .failed)
  }

  @Test func hackerNewsWithNoReadableItemIsAFailureNotAnEmptyList() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    folder.cache.save(savedItems([5]), as: FeedCache.Name.hackerNews, at: feedNow.addingTimeInterval(-60))
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(HackerNewsFeed.topStoriesURL, data: FeedFixtures.hnTopStories([101, 102]))
    for id in [101, 102] { await fetcher.reply(FeedFixtures.hnURL(id), text: "<html>점검 중</html>") }
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    // 빈 목록으로 저장해 캐시를 지우지 않는다.
    #expect(model.status == .staleFailed)
    #expect(model.items == savedItems([5]))
    let cached: (value: [FeedItem], savedAt: Date)? = folder.cache.load(FeedCache.Name.hackerNews)
    #expect(try #require(cached).value == savedItems([5]))
  }

  @Test func hackerNewsWithNoTopStoriesIsEmpty() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(HackerNewsFeed.topStoriesURL, text: "[]")
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    #expect(model.status == .empty)
    #expect(model.state.fetchedAt == feedNow)
    #expect(await fetcher.requests.count == 1)
  }

  @Test func successAfterFailureClearsTheFailureMark() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.fail(HackerNewsFeed.topStoriesURL, with: URLError(.timedOut))
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)
    await model.refresh(now: feedNow)
    #expect(model.status == .failed)

    await serveHackerNews(fetcher, ids: [101])
    await model.refresh(now: feedNow.addingTimeInterval(60))

    #expect(model.status == .loaded)
    #expect(model.state.refreshFailed == false)
    #expect(model.items.map(\.id) == ["101"])
  }

  @Test func refreshWhileAlreadyLoadingDoesNotSendAgain() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveHackerNews(fetcher, ids: [101])
    await fetcher.hold(HackerNewsFeed.topStoriesURL)
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    let first = Task { await model.refresh(now: feedNow) }
    #expect(await fetcher.waitForRequests(1))
    await model.refresh(now: feedNow)
    #expect(await fetcher.requests.count == 1)

    await fetcher.release(HackerNewsFeed.topStoriesURL)
    await first.value
    #expect(model.status == .loaded)
  }

  // MARK: 30분

  @Test func refreshIfStaleWaitsMoreThanThirtyMinutes() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveHackerNews(fetcher, ids: [101, 102])
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)
    await model.refresh(now: feedNow)
    #expect(await fetcher.requests.count == 3)
    #expect(stale == 30 * 60)

    await model.refreshIfStale(now: feedNow.addingTimeInterval(stale))  // 딱 30분: 아직 신선하다
    #expect(await fetcher.requests.count == 3)

    await model.refreshIfStale(now: feedNow.addingTimeInterval(stale + 1))  // 1초 넘음
    #expect(await fetcher.requests.count == 6)
    #expect(model.state.fetchedAt == feedNow.addingTimeInterval(stale + 1))
  }

  @Test func refreshIfStaleCountsFromTheSavedTimeOfTheCache() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    folder.cache.save(savedItems([5]), as: FeedCache.Name.hackerNews, at: feedNow)
    let fetcher = FakeFeedFetcher()
    await serveHackerNews(fetcher, ids: [101])
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    await model.refreshIfStale(now: feedNow.addingTimeInterval(stale))
    #expect(await fetcher.requests.isEmpty)

    await model.refreshIfStale(now: feedNow.addingTimeInterval(stale + 1))
    #expect(await fetcher.requests.count == 2)
  }

  @Test func refreshIfStaleFetchesWhenNothingWasEverFetched() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveHackerNews(fetcher, ids: [101])
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)

    await model.refreshIfStale(now: feedNow)

    #expect(model.status == .loaded)
  }

  @Test func failureDoesNotMoveTheLastSuccessTime() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveHackerNews(fetcher, ids: [101])
    let model = NewsFeedModel(source: .hackerNews, fetcher: fetcher, cache: folder.cache)
    await model.refresh(now: feedNow)
    await fetcher.fail(HackerNewsFeed.topStoriesURL, with: URLError(.timedOut))

    await model.refresh(now: feedNow.addingTimeInterval(600))

    #expect(model.state.fetchedAt == feedNow)
    #expect(model.status == .staleFailed)
  }

  // MARK: GeekNews

  @Test func geekNewsParsesTheFeedAndSavesItUnderItsOwnName() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(GeekNewsFeed.frontPageURL, data: FeedFixtures.geekFrontPage([9002, 9001, 9003]))
    let model = NewsFeedModel(source: .geekNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    #expect(model.status == .loaded)
    #expect(model.items.map(\.id) == ["9002", "9001", "9003"])
    #expect(await fetcher.requests.count == 1)
    #expect(folder.fileNames() == ["geeknews.json"])
    let cached: (value: [FeedItem], savedAt: Date)? = folder.cache.load(FeedCache.Name.geekNews)
    #expect(try #require(cached).value == model.items)
  }

  /// 글 줄이 없는 화면(차단 안내, 모양이 바뀐 첫 화면)은 빈 목록이 아니라 실패다.
  @Test func geekNewsPageWithNoRowsIsFailed() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(GeekNewsFeed.frontPageURL, data: FeedFixtures.geekFrontPage([]))
    let model = NewsFeedModel(source: .geekNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    #expect(model.status == .failed)
  }

  @Test func geekNewsGarbageKeepsTheSavedListAndMarksFailure() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    folder.cache.save(savedItems([7]), as: FeedCache.Name.geekNews, at: feedNow.addingTimeInterval(-60))
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(GeekNewsFeed.frontPageURL, text: "<html>점검 중</html>")
    let model = NewsFeedModel(source: .geekNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    #expect(model.status == .staleFailed)
    #expect(model.items == savedItems([7]))
  }

  @Test func geekNewsFailureWithoutCacheIsFailed() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()
    await fetcher.fail(GeekNewsFeed.frontPageURL, with: URLError(.cannotFindHost))
    let model = NewsFeedModel(source: .geekNews, fetcher: fetcher, cache: folder.cache)

    await model.refresh(now: feedNow)

    #expect(model.status == .failed)
  }

  @Test func geekNewsSendsNothingUntilTheCacheIsStale() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    folder.cache.save(savedItems([7]), as: FeedCache.Name.geekNews, at: feedNow)
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(GeekNewsFeed.frontPageURL, data: FeedFixtures.geekFrontPage([9001]))
    let model = NewsFeedModel(source: .geekNews, fetcher: fetcher, cache: folder.cache)

    await model.refreshIfStale(now: feedNow.addingTimeInterval(stale))
    #expect(await fetcher.requests.isEmpty)

    await model.refreshIfStale(now: feedNow.addingTimeInterval(stale + 1))
    #expect(model.items.map(\.id) == ["9001"])
  }
}
