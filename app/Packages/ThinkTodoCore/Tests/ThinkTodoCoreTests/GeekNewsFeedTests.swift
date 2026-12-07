import Foundation
import Testing

@testable import ThinkTodoCore

// 고정 자료는 GeekNews 첫 화면과 같은 꼴로 지어낸 것이다(실제 글·번호가 아니다).
private func row(
  _ topic: String = "90001", title: String = "예시 제목 1", href: String = "https://example.com/original",
  points: String? = "17", time: String? = "2026-12-07T08:27:24+09:00", comments: String? = "8"
) -> String {
  """
  <div class='topic_row' data-topic-state-id='\(topic)' data-topic-voteable='1'><div class=votenum>1</div>\
  <div class=vote><span id='vote\(topic)'><a class=upvote href='javascript:vote(\(topic), "up");'>▲</a></span></div>\
  <div class=topictitle><span id='dead\(topic)'></span><a href='\(href)' rel='nofollow' class='topic-title-link'>\
  <h2 class='topic-title-heading'>\(title)</h2></a> <span class=topicurl>(example.com)</span></div>\
  <div class='topicdesc'><a href='topic?id=\(topic)' class='c99 breakall'>예시 요약</a></div>\
  <div class='topicinfo'>\(points.map { "<span id='tp\(topic)'>\($0)</span> points" } ?? "") by <a href='/@someone'>예시 작성자</a> \
  \(time.map { "<time class=\"js-relative-time\" datetime=\"\($0)\" data-date=\"2026-12-07\">8시간전</time>" } ?? "")\
  <span id='unvote\(topic)'></span> | \
  \(comments.map { "<a href='topic?id=\(topic)&go=comments' class=u data-topic-comment-count='\($0)'>댓글 \($0)개</a>" } ?? "")\
  </div></div>
  """
}

private func page(_ rows: String...) -> Data {
  Data(
    """
    <!DOCTYPE html><html><head><title>예시</title></head><body><main><article>
    <div class="topics" data-topic-list-page-size="20"><h1 class="visually-hidden">예시 머리글</h1>\(rows.joined())</div>
    </article></main></body></html>
    """.utf8)
}

private func instant(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

private var seoul: Calendar {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
  return calendar
}

private func item(_ id: Int, score: Int? = nil, at time: String? = nil) -> FeedItem {
  FeedItem(
    id: String(id), title: "예시 \(id)", url: URL(string: "https://news.hada.io/topic?id=\(id)")!, score: score,
    publishedAt: time.map(instant))
}

@Suite struct GeekNewsFeedTests {
  @Test func frontPageURLIsTheSiteRoot() {
    #expect(GeekNewsFeed.frontPageURL.absoluteString == "https://news.hada.io/")
  }

  // MARK: 첫 화면 읽기

  @Test func rowBecomesFeedItem() throws {
    let item = try #require(try GeekNewsFeed.parseFrontPage(page(row())).first)
    #expect(item.id == "90001")
    #expect(item.title == "예시 제목 1")
    #expect(item.score == 17)
    #expect(item.comments == 8)
    #expect(item.publishedAt == instant("2026-12-07T08:27:24+09:00"))
  }

  /// 제목의 링크는 바깥 원문일 수 있어서, 열 주소는 글 번호로 만든 GeekNews 글 페이지다.
  @Test func urlIsTheTopicPageNotTheTitleLink() throws {
    let items = try GeekNewsFeed.parseFrontPage(
      page(row("90001", href: "https://example.com/original"), row("90002", href: "topic?id=90002")))
    #expect(
      items.map(\.url.absoluteString) == ["https://news.hada.io/topic?id=90001", "https://news.hada.io/topic?id=90002"]
    )
  }

  @Test func rowsKeepTheSiteOrder() throws {
    let items = try GeekNewsFeed.parseFrontPage(page(row("90003"), row("90001"), row("90002")))
    #expect(items.map(\.id) == ["90003", "90001", "90002"])
  }

  @Test func titleIsDecodedStrippedAndCollapsed() throws {
    let items = try GeekNewsFeed.parseFrontPage(
      page(
        row("90001", title: "예시 &amp; 제목 &lt;2&gt; &quot;따옴&quot; &#39;작은&#39; &#x41;"),
        row("90002", title: "  예시 <b>굵은</b>\n   제목  "),
        row("90003", title: "모르는 &nosuch; 참조와 &amp;lt;")))
    #expect(items.map(\.title) == ["예시 & 제목 <2> \"따옴\" '작은' A", "예시 굵은 제목", "모르는 &nosuch; 참조와 &lt;"])
  }

  @Test func missingPartsAreLeftEmpty() throws {
    let item = try #require(
      try GeekNewsFeed.parseFrontPage(page(row(points: nil, time: nil, comments: nil))).first)
    #expect(item.score == nil)
    #expect(item.comments == nil)
    #expect(item.publishedAt == nil)
  }

  @Test func unreadableTimeIsLeftEmpty() throws {
    let item = try #require(try GeekNewsFeed.parseFrontPage(page(row(time: "not a date"))).first)
    #expect(item.publishedAt == nil)
  }

  @Test func rowsWithoutNumberOrTitleAndRepeatsAreSkipped() throws {
    let items = try GeekNewsFeed.parseFrontPage(
      page(row("abc"), row("90001", title: "  "), row("90002"), row("90002", title: "다시 나온 글"), row("90003")))
    #expect(items.map(\.id) == ["90002", "90003"])
    #expect(items.first?.title == "예시 제목 1")
  }

  /// 차단 안내나 점검 화면처럼 글 줄이 없는 본문은 빈 목록이 아니라 실패다(지난 목록을 덮어쓰지 않게).
  @Test func pageWithoutRowsThrows() {
    #expect(throws: FeedParseError.malformed) { try GeekNewsFeed.parseFrontPage(page()) }
    #expect(throws: FeedParseError.malformed) { try GeekNewsFeed.parseFrontPage(Data("Forbidden".utf8)) }
    #expect(throws: FeedParseError.malformed) { try GeekNewsFeed.parseFrontPage(Data()) }
    #expect(throws: FeedParseError.malformed) { try GeekNewsFeed.parseFrontPage(page(row("abc"))) }
  }

  // MARK: 오늘자 인기순

  private let now = instant("2026-12-07T16:00:00+09:00")

  @Test func todaysItemsComeFirstByScore() {
    let ranked = [
      item(1, score: 10, at: "2026-12-07T10:00:00+09:00"),
      item(2, score: 90, at: "2026-12-06T10:00:00+09:00"),
      item(3, score: 30, at: "2026-12-07T09:00:00+09:00"),
      item(4, score: 20, at: "2026-12-07T15:00:00+09:00"),
    ]
    let sorted = GeekNewsFeed.popularToday(ranked, now: now, calendar: seoul)
    #expect(sorted.map(\.id) == ["3", "4", "1", "2"])
  }

  @Test func equalScoresKeepTheSiteOrder() {
    let ranked = [
      item(1, score: 5, at: "2026-12-07T10:00:00+09:00"),
      item(2, score: 5, at: "2026-12-07T11:00:00+09:00"),
      item(3, at: "2026-12-07T12:00:00+09:00"),
      item(4, score: 5, at: "2026-12-07T13:00:00+09:00"),
    ]
    #expect(GeekNewsFeed.popularToday(ranked, now: now, calendar: seoul).map(\.id) == ["1", "2", "4", "3"])
  }

  /// 오늘 글이 모자라면(자정 직후) 나머지를 사이트 순위대로 채운다. 올라온 때를 모르는 글은 오늘 글이 아니다.
  @Test func olderItemsFillTheRestInSiteOrder() {
    let ranked = [
      item(1, score: 50, at: "2026-12-06T23:00:00+09:00"),
      item(2, score: 99),
      item(3, score: 1, at: "2026-12-07T00:05:00+09:00"),
      item(4, score: 70, at: "2026-12-05T10:00:00+09:00"),
    ]
    #expect(GeekNewsFeed.popularToday(ranked, now: now, calendar: seoul).map(\.id) == ["3", "1", "2", "4"])
    #expect(GeekNewsFeed.popularToday(ranked, now: now, calendar: seoul, limit: 2).map(\.id) == ["3", "1"])
  }

  /// 오늘은 달력의 날짜로 가른다: 한국 시각 자정 앞뒤가 UTC로는 같은 날이어도 다른 날이다.
  @Test func todayFollowsTheCalendarDay() {
    let ranked = [
      item(1, score: 80, at: "2026-12-06T23:59:59+09:00"),
      item(2, score: 3, at: "2026-12-07T00:00:00+09:00"),
    ]
    #expect(GeekNewsFeed.popularToday(ranked, now: now, calendar: seoul).map(\.id) == ["2", "1"])
  }

  @Test func limitAndEmptyInput() {
    let ranked = (1...12).map { item($0, score: $0, at: "2026-12-07T10:00:00+09:00") }
    #expect(GeekNewsFeed.popularToday(ranked, now: now, calendar: seoul).map(\.id) == (3...12).reversed().map(String.init))
    #expect(GeekNewsFeed.popularToday(ranked, now: now, calendar: seoul, limit: 0).isEmpty)
    #expect(GeekNewsFeed.popularToday(ranked, now: now, calendar: seoul, limit: -1).isEmpty)
    #expect(GeekNewsFeed.popularToday([], now: now, calendar: seoul).isEmpty)
  }
}
