import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 실제 `URLSessionFeedFetcher.data`는 부르지 않는다(네트워크 금지). 설정만 확인한다.
@Suite struct FeedFetcherTests {
  @Test func refusingFetcherThrowsForRequestsAndAddresses() async {
    let fetcher = RefusingFeedFetcher()
    let url = URL(string: "https://example.com/feed")!

    await #expect(throws: FeedFetchRefused.self) { try await fetcher.data(for: URLRequest(url: url)) }
    await #expect(throws: FeedFetchRefused.self) { try await fetcher.data(from: url) }
  }

  @Test func refusalCarriesNoAddress() async {
    let fetcher = RefusingFeedFetcher()
    let url = URL(string: "https://example.com/job-search?access-key=test-key")!

    do {
      _ = try await fetcher.data(from: url)
      Issue.record("던져야 한다")
    } catch {
      #expect(!String(describing: error).contains("test-key"))
      #expect(!String(reflecting: error).contains("test-key"))
      #expect(!error.localizedDescription.contains("test-key"))
    }
  }

  @Test func sessionIsEphemeralWithFifteenSecondTimeout() {
    let configuration = URLSessionFeedFetcher.makeConfiguration()

    #expect(configuration.timeoutIntervalForRequest == 15)
    #expect(configuration.timeoutIntervalForResource == 15)
    // 주소(키가 실린다)를 URL 캐시에 남기지 않는다.
    #expect(configuration.urlCache == nil)
    #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
    #expect(configuration.httpCookieStorage == nil)
  }
}
