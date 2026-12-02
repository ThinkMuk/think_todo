import Foundation
import Observation
import ThinkTodoCore

/// 읽을거리 넷(Hacker News·GeekNews·매일메일)과 채용 카드가 쓰는 모델을 한 곳에서 만들고 한꺼번에 새로 받는다.
/// 만들 때는 캐시만 읽고 네트워크는 부르지 않는다. 한 곳이 실패해도 나머지는 계속 받는다.
@MainActor @Observable
final class FeedCenter {
  let hackerNews: NewsFeedModel
  let geekNews: NewsFeedModel
  let maeil: MaeilMailModel
  let jobs: JobsModel

  init(dependencies: FeedDependencies, today: CalendarDate, now: Date) {
    let cache = FeedCache(directory: dependencies.cacheDirectory)
    hackerNews = NewsFeedModel(source: .hackerNews, fetcher: dependencies.fetcher, cache: cache)
    geekNews = NewsFeedModel(source: .geekNews, fetcher: dependencies.fetcher, cache: cache)
    maeil = MaeilMailModel(
      fetcher: dependencies.fetcher, cache: cache, defaults: dependencies.defaults, today: today)
    jobs = JobsModel(
      fetcher: dependencies.fetcher, keyStore: dependencies.saraminKeyStore, cache: cache, now: now)
  }

  /// 네 곳을 동시에 새로 받는다(새로고침 단추).
  func refreshAll(now: Date, today: CalendarDate) async {
    async let news: Void = hackerNews.refresh(now: now)
    async let geek: Void = geekNews.refresh(now: now)
    async let maeilMail: Void = maeil.refresh(today: today, now: now)
    async let jobList: Void = jobs.refresh(now: now)
    _ = await (news, geek, maeilMail, jobList)
  }

  /// 네 곳을 동시에 부르되 각자의 묵은 정도(뉴스·매일메일 30분, 채용 6시간)를 넘었을 때만 받는다.
  func refreshIfStale(now: Date, today: CalendarDate) async {
    async let news: Void = hackerNews.refreshIfStale(now: now)
    async let geek: Void = geekNews.refreshIfStale(now: now)
    async let maeilMail: Void = maeil.refreshIfStale(today: today, now: now)
    async let jobList: Void = jobs.refreshIfStale(now: now)
    _ = await (news, geek, maeilMail, jobList)
  }
}
