import Foundation
import Testing

@testable import ThinkTodoCore

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func item(
  score: Int? = nil, comments: Int? = nil, ago seconds: TimeInterval? = nil
) -> FeedItem {
  FeedItem(
    id: "1", title: "예시 제목 1", url: URL(string: "https://example.com/a")!,
    score: score, comments: comments, publishedAt: seconds.map { now.addingTimeInterval(-$0) })
}

@Suite struct FeedLinkTests {
  @Test func opensOnlyHttpAndHttps() throws {
    let https = try #require(URL(string: "https://example.com/a?b=1"))
    let http = try #require(URL(string: "http://example.com/a"))
    #expect(FeedLink.openable(https) == https)
    #expect(FeedLink.openable(http) == http)
    #expect(FeedLink.openable(URL(string: "HTTPS://example.com/a")) != nil)
  }

  @Test func refusesOtherSchemesAndMissingHosts() throws {
    #expect(FeedLink.openable(nil) == nil)
    for text in [
      "javascript:alert(1)", "file:///etc/hosts", "mailto:a@example.com", "ftp://example.com/a",
      "data:text/html,hi", "example.com/a", "/relative/path", "https:", "https:///nohost",
    ] {
      #expect(FeedLink.openable(URL(string: text)) == nil, "\(text)")
    }
  }
}

@Suite struct FeedTextTests {
  @Test func agoFollowsDesignWording() {
    #expect(FeedText.ago(now, now: now) == "방금")
    #expect(FeedText.ago(now.addingTimeInterval(-59), now: now) == "방금")
    #expect(FeedText.ago(now.addingTimeInterval(-60), now: now) == "1분 전")
    #expect(FeedText.ago(now.addingTimeInterval(-32 * 60), now: now) == "32분 전")
    #expect(FeedText.ago(now.addingTimeInterval(-(59 * 60 + 59)), now: now) == "59분 전")
    #expect(FeedText.ago(now.addingTimeInterval(-3600), now: now) == "1시간 전")
    #expect(FeedText.ago(now.addingTimeInterval(-(23 * 3600 + 3599)), now: now) == "23시간 전")
    #expect(FeedText.ago(now.addingTimeInterval(-86_400), now: now) == "1일 전")
    #expect(FeedText.ago(now.addingTimeInterval(-3 * 86_400 - 5), now: now) == "3일 전")
  }

  @Test func futureTimeReadsAsJustNow() {
    // 기기 시계가 어긋나 가져온 때가 미래로 보여도 음수 글자가 나오지 않는다.
    #expect(FeedText.ago(now.addingTimeInterval(30), now: now) == "방금")
    #expect(FeedText.ago(now.addingTimeInterval(86_400 * 5), now: now) == "방금")
  }

  @Test func metaWithScoreCommentsAndAge() {
    #expect(FeedText.meta(item(score: 412, comments: 96, ago: 3 * 3600), now: now) == "412점 · 댓글 96 · 3시간 전")
    #expect(FeedText.meta(item(score: 0, comments: 0, ago: 10), now: now) == "0점 · 댓글 0 · 방금")
  }

  @Test func metaWithAgeOnlyForGeekNews() {
    #expect(FeedText.meta(item(ago: 32 * 60), now: now) == "32분 전")
  }

  @Test func metaSkipsMissingParts() {
    #expect(FeedText.meta(item(score: 7, ago: 3600), now: now) == "7점 · 1시간 전")
    #expect(FeedText.meta(item(comments: 3, ago: 3600), now: now) == "댓글 3 · 1시간 전")
    #expect(FeedText.meta(item(score: 7, comments: 3), now: now) == "7점 · 댓글 3")
    #expect(FeedText.meta(item(), now: now) == "")
  }
}

/// 가짜 가져오기. 요청을 기록하고 정해 둔 본문을 돌려준다(네트워크에 나가지 않는다).
private actor RecordingFetcher: FeedFetching {
  private(set) var requests: [URLRequest] = []

  func data(for request: URLRequest) async throws -> Data {
    requests.append(request)
    return Data("ok".utf8)
  }
}

@Suite struct FeedFetchingTests {
  @Test func dataFromURLSendsAGetRequestForThatURL() async throws {
    let fetcher = RecordingFetcher()
    let url = try #require(URL(string: "https://example.com/feed.json"))

    let body = try await fetcher.data(from: url)

    #expect(String(decoding: body, as: UTF8.self) == "ok")
    let requests = await fetcher.requests
    #expect(requests.count == 1)
    #expect(requests.first?.url == url)
    #expect(requests.first?.httpMethod == "GET")
  }

  @Test func feedItemRoundTripsThroughJSON() throws {
    let original = item(score: 5, comments: 2, ago: 100)
    let data = try JSONEncoder().encode(original)
    #expect(try JSONDecoder().decode(FeedItem.self, from: data) == original)
  }
}
