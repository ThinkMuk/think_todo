import Foundation
import Observation
import ThinkTodoCore

/// Hacker News나 GeekNews 한 곳의 읽을거리 목록. 시작할 때 캐시만 읽고(네트워크 없음), 새로 받기는 부르는 쪽이 정한다.
/// 받기에 실패하면 지난 목록과 받은 시각을 그대로 두고 실패 표시만 켠다.
@MainActor @Observable
final class NewsFeedModel {
  enum Source {
    case hackerNews
    case geekNews
  }

  /// 마지막으로 받은 뒤 이만큼(30분) 넘으면 `refreshIfStale`이 다시 받는다.
  static let staleInterval: TimeInterval = 30 * 60
  /// 카드에 보이는 글 수.
  nonisolated static let itemLimit = 10

  let source: Source
  private(set) var state = FeedState<[FeedItem]>()

  var items: [FeedItem] { state.value ?? [] }
  var status: FeedStatus { state.status }

  private let fetcher: any FeedFetching
  private let cache: FeedCache

  init(source: Source, fetcher: any FeedFetching, cache: FeedCache) {
    self.source = source
    self.fetcher = fetcher
    self.cache = cache
    if let cached: (value: [FeedItem], savedAt: Date) = cache.load(cacheName) {
      state.value = cached.value
      state.fetchedAt = cached.savedAt
    }
  }

  /// 지금 새로 받는다. 이미 받는 중이면 아무것도 하지 않는다.
  func refresh(now: Date) async {
    guard !state.isLoading else { return }
    state.isLoading = true
    let fetched = await Self.fetch(source, using: fetcher, now: now)
    state.isLoading = false
    // 취소된 받기는 실패로 치지 않는다(화면이 사라지며 끊긴 것).
    guard !Task.isCancelled else { return }

    guard let fetched else {
      state.refreshFailed = true
      return
    }
    state.value = fetched
    state.fetchedAt = now
    state.refreshFailed = false
    cache.save(fetched, as: cacheName, at: now)
  }

  /// 마지막으로 받은 지 30분을 넘었거나 받은 적이 없을 때만 받는다.
  func refreshIfStale(now: Date) async {
    guard state.isStale(now: now, after: Self.staleInterval) else { return }
    await refresh(now: now)
  }

  private var cacheName: String {
    switch source {
    case .hackerNews: FeedCache.Name.hackerNews
    case .geekNews: FeedCache.Name.geekNews
    }
  }

  /// 받기와 해석. 실패는 이유를 담지 않고 nil로만 돌려준다(오류에 주소가 실릴 수 있어 버린다).
  /// 빈 목록은 실패가 아니다: 출처가 정말 비었다. GeekNews는 오늘 글을 점수순으로 앞에 둔다(`now`가 오늘을 정한다).
  private nonisolated static func fetch(_ source: Source, using fetcher: any FeedFetching, now: Date) async
    -> [FeedItem]?
  {
    do {
      switch source {
      case .hackerNews:
        return try await fetchHackerNews(using: fetcher)
      case .geekNews:
        let data = try await fetcher.data(from: GeekNewsFeed.frontPageURL)
        return GeekNewsFeed.popularToday(try GeekNewsFeed.parseFrontPage(data), now: now, limit: itemLimit)
      }
    } catch {
      return nil
    }
  }

  /// 상위 글 번호를 받고 글마다 동시에 받는다. 순서는 번호 목록 그대로다.
  /// 읽을 수 없는 글은 빼고, 하나라도 받기에 실패하면 전체가 실패다. 번호는 있는데 읽은 글이 하나도 없어도 실패다.
  private nonisolated static func fetchHackerNews(using fetcher: any FeedFetching) async throws -> [FeedItem] {
    let listData = try await fetcher.data(from: HackerNewsFeed.topStoriesURL)
    let ids = try HackerNewsFeed.parseTopStories(listData, limit: itemLimit)
    guard !ids.isEmpty else { return [] }

    let parsed = try await withThrowingTaskGroup(of: (index: Int, item: FeedItem?).self) { group in
      for (index, id) in ids.enumerated() {
        group.addTask {
          let data = try await fetcher.data(from: HackerNewsFeed.itemURL(id: id))
          return (index, HackerNewsFeed.parseItem(data))
        }
      }
      var results: [(index: Int, item: FeedItem?)] = []
      for try await result in group { results.append(result) }
      return results
    }
    let items = parsed.sorted { $0.index < $1.index }.compactMap(\.item)
    guard !items.isEmpty else { throw FeedParseError.malformed }
    return items
  }
}
