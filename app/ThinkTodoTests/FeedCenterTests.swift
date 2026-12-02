import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@MainActor
@Suite struct FeedCenterTests {
  private let today = CalendarDate(year: 2026, month: 12, day: 2)

  private func dependencies(
    _ fetcher: FakeFeedFetcher, _ folder: FeedTestFolder, key: String? = "test-key"
  ) -> FeedDependencies {
    FeedDependencies(
      fetcher: fetcher, saraminKeyStore: InMemoryAPIKeyStore(key), cacheDirectory: folder.url,
      defaults: throwawayDefaults())
  }

  /// HN 두 건, GeekNews 한 건, 매일메일(백엔드) 5건, 사람인 한 건을 주소별로 준비한다.
  private func serveEverything(_ fetcher: FakeFeedFetcher) async {
    await fetcher.reply(HackerNewsFeed.topStoriesURL, data: FeedFixtures.hnTopStories([101, 102]))
    for id in [101, 102] { await fetcher.reply(FeedFixtures.hnURL(id), data: FeedFixtures.hnItem(id)) }
    await fetcher.reply(GeekNewsFeed.feedURL, data: FeedFixtures.geekFeed([9001]))
    await fetcher.reply(MaeilTrack.backend.tocURL, text: FeedFixtures.maeilTOC(.backend, count: 5))
    for number in 1...5 {
      await fetcher.reply(
        MaeilTrack.backend.contentURL(number: number), text: FeedFixtures.maeilBody("예시 답변 \(number)"))
    }
    await fetcher.reply(
      SaraminAPI.endpoint,
      data: FeedFixtures.saraminBody([FeedFixtures.saraminJob(1, opens: feedNow.timeIntervalSince1970 - 3600)]))
  }

  // HN 3건 + Geek 1건 + 매일메일 2건 + 사람인 1건.
  private let allRequests = 7

  @Test func startsWithEveryCardLoadingAndSendsNothing() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()

    let center = FeedCenter(dependencies: dependencies(fetcher, folder), today: today, now: feedNow)

    #expect(center.hackerNews.status == .loading)
    #expect(center.geekNews.status == .loading)
    #expect(center.maeil.status == .loading)
    #expect(center.jobs.status == .loading)
    #expect(await fetcher.requests.isEmpty)
  }

  @Test func refreshAllFillsEveryModel() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveEverything(fetcher)
    let center = FeedCenter(dependencies: dependencies(fetcher, folder), today: today, now: feedNow)

    await center.refreshAll(now: feedNow, today: today)

    #expect(center.hackerNews.status == .loaded)
    #expect(center.hackerNews.items.map(\.id) == ["101", "102"])
    #expect(center.geekNews.status == .loaded)
    #expect(center.maeil.status == .loaded)
    #expect(center.jobs.status == .loaded)
    #expect(await fetcher.requests.count == allRequests)
    #expect(
      folder.fileNames().contains("hackernews.json") && folder.fileNames().contains("geeknews.json")
        && folder.fileNames().contains("saramin.json") && folder.fileNames().contains("maeil-backend-toc.json"))
  }

  @Test func refreshIfStaleSendsOnlyOnceWhileEverythingIsFresh() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveEverything(fetcher)
    let center = FeedCenter(dependencies: dependencies(fetcher, folder), today: today, now: feedNow)

    await center.refreshIfStale(now: feedNow, today: today)
    #expect(await fetcher.requests.count == allRequests)

    await center.refreshIfStale(now: feedNow.addingTimeInterval(60), today: today)
    #expect(await fetcher.requests.count == allRequests)
  }

  @Test func refreshIfStaleAfterThirtyOneMinutesRefreshesNewsButNotJobs() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveEverything(fetcher)
    let center = FeedCenter(dependencies: dependencies(fetcher, folder), today: today, now: feedNow)
    await center.refreshAll(now: feedNow, today: today)

    await center.refreshIfStale(now: feedNow.addingTimeInterval(31 * 60), today: today)

    // 사람인(6시간)은 그대로, 나머지(30분)는 다시 받는다.
    #expect(await fetcher.requestCount(for: SaraminAPI.endpoint) == 1)
    #expect(await fetcher.requestCount(for: HackerNewsFeed.topStoriesURL) == 2)
    #expect(await fetcher.requestCount(for: GeekNewsFeed.feedURL) == 2)
    #expect(await fetcher.requestCount(for: MaeilTrack.backend.tocURL) == 2)
  }

  @Test func oneFailingSourceDoesNotStopTheOthers() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveEverything(fetcher)
    await fetcher.fail(GeekNewsFeed.feedURL, with: URLError(.timedOut))
    let center = FeedCenter(dependencies: dependencies(fetcher, folder), today: today, now: feedNow)

    await center.refreshAll(now: feedNow, today: today)

    #expect(center.geekNews.status == .failed)
    #expect(center.hackerNews.status == .loaded)
    #expect(center.maeil.status == .loaded)
    #expect(center.jobs.status == .loaded)
  }

  @Test func withoutAKeyJobsSendsNothingButTheRestRefresh() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serveEverything(fetcher)
    let center = FeedCenter(dependencies: dependencies(fetcher, folder, key: nil), today: today, now: feedNow)

    await center.refreshAll(now: feedNow, today: today)

    #expect(center.jobs.status == .noKey)
    #expect(await fetcher.requestCount(for: SaraminAPI.endpoint) == 0)
    #expect(await fetcher.requests.count == allRequests - 1)
    #expect(center.hackerNews.status == .loaded)
  }

  @Test func eachCardReadsItsOwnCacheAtStart() {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    folder.cache.save(
      [FeedItem(id: "1", title: "저장해 둔 글", url: URL(string: "https://example.com/a")!)],
      as: FeedCache.Name.hackerNews, at: feedNow)

    let center = FeedCenter(dependencies: dependencies(FakeFeedFetcher(), folder), today: today, now: feedNow)

    #expect(center.hackerNews.status == .loaded)
    #expect(center.geekNews.status == .loading)
  }

  #if os(macOS)
    @Test func appScreensBuildsTheFeedCenterFromTheEnvironmentWithoutRequests() async throws {
      let folder = FeedTestFolder()
      let fetcher = FakeFeedFetcher()
      let environment = try AppEnvironment(mode: .test, feeds: dependencies(fetcher, folder))
      let scheduler = SyncScheduler(connection: EnvironmentSyncConnection(environment))

      let screens = AppScreens(environment: environment, scheduler: scheduler, now: { today })

      #expect(screens.feeds.hackerNews.status == .loading)
      #expect(screens.feeds.maeil.question == nil)
      // 아직 아무도 새로 받기를 부르지 않는다.
      #expect(await fetcher.requests.isEmpty)
    }
  #endif
}
