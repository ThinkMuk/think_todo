import Foundation
import Testing

@testable import ThinkTodoCore

// 고정 자료는 같은 형식으로 지어낸 것이다(실제 글 번호·제목·주소가 아니다).
private func data(_ json: String) -> Data { Data(json.utf8) }

private let storyJSON = """
  {"by":"user_a","descendants":45,"id":90001,"kids":[90002,90003],"score":123,"time":1796000000,
   "title":"예시 제목 1","type":"story","url":"https://example.com/a?x=1"}
  """

@Suite struct HackerNewsFeedTests {
  // MARK: 주소

  @Test func urlsFollowTheOfficialShape() {
    #expect(HackerNewsFeed.topStoriesURL.absoluteString == "https://hacker-news.firebaseio.com/v0/topstories.json")
    #expect(HackerNewsFeed.itemURL(id: 90001).absoluteString == "https://hacker-news.firebaseio.com/v0/item/90001.json")
    #expect(HackerNewsFeed.discussionURL(id: 90001).absoluteString == "https://news.ycombinator.com/item?id=90001")
  }

  // MARK: 상위 글 목록

  @Test func topStoriesKeepsTheFirstTenByDefault() throws {
    let ids = Array(90001...90030)
    let body = data("[" + ids.map(String.init).joined(separator: ",") + "]")
    #expect(try HackerNewsFeed.parseTopStories(body) == Array(90001...90010))
  }

  @Test func topStoriesHonorsLimit() throws {
    let body = data("[90001,90002,90003,90004]")
    #expect(try HackerNewsFeed.parseTopStories(body, limit: 3) == [90001, 90002, 90003])
    #expect(try HackerNewsFeed.parseTopStories(body, limit: 10) == [90001, 90002, 90003, 90004])
    #expect(try HackerNewsFeed.parseTopStories(body, limit: 0) == [])
    #expect(try HackerNewsFeed.parseTopStories(body, limit: -2) == [])
  }

  @Test func topStoriesAcceptsAnEmptyListAndSkipsNonNumbers() throws {
    #expect(try HackerNewsFeed.parseTopStories(data("[]")) == [])
    #expect(try HackerNewsFeed.parseTopStories(data("[90001,null,\"x\",true,90002]")) == [90001, 90002])
  }

  @Test func topStoriesRejectsAnythingButAnArray() {
    for body in ["", "null", "{\"a\":1}", "not json", "<html></html>", "\"90001\""] {
      #expect(throws: FeedParseError.malformed, "\(body)") {
        try HackerNewsFeed.parseTopStories(data(body))
      }
    }
  }

  // MARK: 글 한 건

  @Test func storyBecomesFeedItem() throws {
    let item = try #require(HackerNewsFeed.parseItem(data(storyJSON)))
    #expect(item.id == "90001")
    #expect(item.title == "예시 제목 1")
    #expect(item.url.absoluteString == "https://example.com/a?x=1")
    #expect(item.score == 123)
    #expect(item.comments == 45)
    #expect(item.publishedAt == Date(timeIntervalSince1970: 1_796_000_000))
  }

  @Test func storyWithoutUrlOpensTheDiscussionPage() throws {
    let item = try #require(
      HackerNewsFeed.parseItem(
        data(#"{"id":90002,"type":"story","title":"Ask HN: 예시 질문","text":"본문","score":5,"descendants":0,"time":1796000000}"#)))
    #expect(item.url == HackerNewsFeed.discussionURL(id: 90002))
    #expect(item.comments == 0)
  }

  @Test func storyWithUnopenableUrlOpensTheDiscussionPage() throws {
    for url in ["", "javascript:alert(1)", "ftp://example.com/a", "file:///etc/hosts", "example.com/a", " "] {
      let json = #"{"id":90003,"type":"story","title":"예시 제목 3","url":"\#(url)","score":1,"time":1796000000}"#
      let item = try #require(HackerNewsFeed.parseItem(data(json)), "\(url)")
      #expect(item.url == HackerNewsFeed.discussionURL(id: 90003), "\(url)")
    }
  }

  @Test func nonStoriesAndRemovedStoriesAreNil() {
    let cases = [
      #"{"id":90004,"type":"job","title":"예시 채용","url":"https://example.com/j","time":1796000000}"#,
      #"{"id":90004,"type":"poll","title":"예시 투표","time":1796000000}"#,
      #"{"id":90004,"type":"comment","text":"예시","time":1796000000}"#,
      #"{"id":90004,"type":"story","title":"예시 제목","deleted":true,"time":1796000000}"#,
      #"{"id":90004,"type":"story","title":"예시 제목","dead":true,"time":1796000000}"#,
      #"{"id":90004,"deleted":true,"time":1796000000}"#,
      #"{"id":90004,"title":"예시 제목","url":"https://example.com/a"}"#,  // type 없음
    ]
    for json in cases {
      #expect(HackerNewsFeed.parseItem(data(json)) == nil, "\(json)")
    }
  }

  @Test func missingBodyOrTitleIsNil() {
    for body in ["null", "", "not json", "[]", "\"x\"", "42"] {
      #expect(HackerNewsFeed.parseItem(data(body)) == nil, "\(body)")
    }
    let noTitles = [
      #"{"id":90005,"type":"story","url":"https://example.com/a"}"#,
      #"{"id":90005,"type":"story","title":null,"url":"https://example.com/a"}"#,
      #"{"id":90005,"type":"story","title":"","url":"https://example.com/a"}"#,
      #"{"id":90005,"type":"story","title":"   ","url":"https://example.com/a"}"#,
    ]
    for json in noTitles {
      #expect(HackerNewsFeed.parseItem(data(json)) == nil, "\(json)")
    }
    // id가 없으면 열 곳도 키도 없다.
    #expect(HackerNewsFeed.parseItem(data(#"{"type":"story","title":"예시 제목","url":"https://example.com/a"}"#)) == nil)
  }

  @Test func optionalNumbersMayBeMissingOrTextual() throws {
    let bare = try #require(
      HackerNewsFeed.parseItem(data(#"{"id":90006,"type":"story","title":"예시 제목 6","url":"https://example.com/6"}"#)))
    #expect(bare.score == nil)
    #expect(bare.comments == nil)
    #expect(bare.publishedAt == nil)

    // 숫자가 문자열로 와도 읽는다. 참/거짓 값은 숫자로 읽지 않는다.
    let loose = try #require(
      HackerNewsFeed.parseItem(
        data(#"{"id":"90007","type":"story","title":" 예시 제목 7 ","url":"https://example.com/7","score":"12","descendants":true,"time":"1796000000"}"#)))
    #expect(loose.id == "90007")
    #expect(loose.title == "예시 제목 7")
    #expect(loose.score == 12)
    #expect(loose.comments == nil)
    #expect(loose.publishedAt == Date(timeIntervalSince1970: 1_796_000_000))
  }
}
