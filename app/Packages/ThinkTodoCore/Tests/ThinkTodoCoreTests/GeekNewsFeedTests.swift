import Foundation
import Testing

@testable import ThinkTodoCore

// 고정 자료는 Atom 피드와 같은 꼴로 지어낸 것이다(실제 글·번호가 아니다).
private func data(_ xml: String) -> Data { Data(xml.utf8) }

private func entry(
  title: String = "<![CDATA[예시 제목 1]]>", id: String = "https://news.hada.io/topic?id=90001",
  published: String? = "2026-12-02T09:30:00+09:00", updated: String? = "2026-12-02T09:35:00+09:00"
) -> String {
  """
  <entry>
    <title>\(title)</title>
    <link rel='alternate' type='text/html' href='https://news.hada.io/topic?id=90001&amp;utm_source=feed'/>
    <id>\(id)</id>
    \(published.map { "<published>\($0)</published>" } ?? "")
    \(updated.map { "<updated>\($0)</updated>" } ?? "")
    <author><name>예시 작성자</name></author>
    <content type='html'><![CDATA[<p>예시 요약</p>]]></content>
  </entry>
  """
}

private func feed(_ entries: String...) -> Data {
  data(
    """
    <?xml version='1.0' encoding='UTF-8'?>
    <feed xmlns='http://www.w3.org/2005/Atom'>
      <title>예시 피드 제목</title>
      <id>https://example.com/feed-id</id>
      <updated>2026-12-02T10:00:00+09:00</updated>
      <author><name>예시 피드 작성자</name></author>
      \(entries.joined(separator: "\n"))
    </feed>
    """)
}

@Suite struct GeekNewsFeedTests {
  @Test func feedURLIsTheOfficialAtomPath() {
    #expect(GeekNewsFeed.feedURL.absoluteString == "https://news.hada.io/rss/news")
  }

  @Test func entryBecomesFeedItem() throws {
    let items = try GeekNewsFeed.parse(feed(entry()))
    #expect(items.count == 1)
    let item = try #require(items.first)
    #expect(item.id == "90001")
    #expect(item.title == "예시 제목 1")
    // 피드의 link는 추적 파라미터가 붙은 것이고, 여는 주소는 id에서 만든 깨끗한 주소다.
    #expect(item.url.absoluteString == "https://news.hada.io/topic?id=90001")
    #expect(item.publishedAt == Date(timeIntervalSince1970: 1_796_171_400))
    #expect(item.score == nil)
    #expect(item.comments == nil)
  }

  @Test func keepsFeedOrderAndOnlyDirectChildrenOfEntry() throws {
    let items = try GeekNewsFeed.parse(
      feed(
        entry(title: "<![CDATA[예시 제목 1]]>", id: "https://news.hada.io/topic?id=90001"),
        entry(title: "<![CDATA[예시 제목 2]]>", id: "https://news.hada.io/topic?id=90002"),
        entry(title: "<![CDATA[예시 제목 3]]>", id: "https://news.hada.io/topic?id=90003")))
    #expect(items.map(\.title) == ["예시 제목 1", "예시 제목 2", "예시 제목 3"])
    #expect(items.map(\.id) == ["90001", "90002", "90003"])
    // 피드 머리의 title·id·updated와 author/name은 항목에 섞이지 않는다.
    #expect(!items.contains { $0.title.contains("예시 피드") })
  }

  @Test func titleMayBePlainTextOrCDATAAndIsTrimmed() throws {
    let items = try GeekNewsFeed.parse(
      feed(
        entry(title: "  예시 &amp; 제목 &lt;2&gt;  ", id: "https://news.hada.io/topic?id=90002"),
        entry(title: "\n  <![CDATA[ 예시 <b>제목</b> 3 ]]>\n", id: "https://news.hada.io/topic?id=90003"),
        entry(title: "앞<![CDATA[ & ]]>뒤", id: "https://news.hada.io/topic?id=90004")))
    #expect(items.map(\.title) == ["예시 & 제목 <2>", "예시 <b>제목</b> 3", "앞 & 뒤"])
  }

  @Test func publishedFallsBackToUpdatedThenNil() throws {
    let items = try GeekNewsFeed.parse(
      feed(
        entry(id: "https://news.hada.io/topic?id=90001", published: nil, updated: "2026-12-02T09:35:00+09:00"),
        entry(id: "https://news.hada.io/topic?id=90002", published: nil, updated: nil),
        entry(id: "https://news.hada.io/topic?id=90003", published: "2026-12-02T00:30:00Z", updated: nil),
        entry(id: "https://news.hada.io/topic?id=90004", published: "not a date", updated: "2026-12-02T09:35:00+09:00")))
    #expect(items[0].publishedAt == Date(timeIntervalSince1970: 1_796_171_700))
    #expect(items[1].publishedAt == nil)
    #expect(items[2].publishedAt == Date(timeIntervalSince1970: 1_796_171_400))
    // 글자가 날짜가 아니면 updated로 넘어간다.
    #expect(items[3].publishedAt == Date(timeIntervalSince1970: 1_796_171_700))
  }

  @Test func onlyTheKnownTopicIdShapeBecomesAnOpenAddress() throws {
    let skipped = [
      "https://news.hada.io/topic?id=abc", "https://news.hada.io/topic", "https://news.hada.io/topic?id=",
      "https://news.hada.io/other?id=90001", "https://example.com/topic?id=90001", "http://news.hada.io/topic?id=90001",
      "javascript:alert(1)", "", "90001",
    ]
    let valid = entry(title: "<![CDATA[예시 제목 9]]>", id: "https://news.hada.io/topic?id=90009")
    for id in skipped {
      let items = try GeekNewsFeed.parse(feed(entry(id: id), valid))
      #expect(items.map(\.id) == ["90009"], "\(id)")
    }
    // 주소 뒤에 추적 파라미터가 붙어 와도 글 번호로 깨끗한 주소를 만든다.
    let tracked = try GeekNewsFeed.parse(
      feed(entry(id: " https://news.hada.io/topic?id=90005&amp;utm_source=feed ")))
    #expect(tracked.first?.url.absoluteString == "https://news.hada.io/topic?id=90005")
  }

  @Test func entriesWithoutTitleOrWithDuplicateIdAreSkipped() throws {
    let items = try GeekNewsFeed.parse(
      feed(
        entry(title: "   ", id: "https://news.hada.io/topic?id=90001"),
        entry(title: "<![CDATA[예시 제목 2]]>", id: "https://news.hada.io/topic?id=90002"),
        entry(title: "<![CDATA[예시 제목 2 다시]]>", id: "https://news.hada.io/topic?id=90002")))
    #expect(items.map(\.title) == ["예시 제목 2"])
  }

  @Test func limitCountsOnlyUsableEntries() throws {
    let entries = (1...15).map { number in
      entry(
        title: "<![CDATA[예시 제목 \(number)]]>",
        id: number == 2 ? "broken" : "https://news.hada.io/topic?id=\(90_000 + number)")
    }
    let body = data(
      "<feed xmlns='http://www.w3.org/2005/Atom'>" + entries.joined() + "</feed>")
    let defaults = try GeekNewsFeed.parse(body)
    #expect(defaults.count == 10)
    #expect(defaults.first?.title == "예시 제목 1")
    #expect(defaults.last?.title == "예시 제목 11")  // 2번을 건너뛴 만큼 밀린다
    #expect(try GeekNewsFeed.parse(body, limit: 3).count == 3)
    #expect(try GeekNewsFeed.parse(body, limit: 0).isEmpty)
    #expect(try GeekNewsFeed.parse(body, limit: -1).isEmpty)
  }

  @Test func emptyFeedIsAnEmptyList() throws {
    #expect(try GeekNewsFeed.parse(feed()).isEmpty)
  }

  @Test func rejectsBodiesThatAreNotAnAtomFeed() {
    let bodies = [
      "",
      "not xml at all",
      "<html><body>점검 중</body></html>",
      "<rss version='2.0'><channel><item><title>예시</title></item></channel></rss>",
      "<feed xmlns='http://www.w3.org/2005/Atom'><entry><title>잘린",
      "<feed><entry><title>예시</entry></feed>",
    ]
    for body in bodies {
      #expect(throws: FeedParseError.malformed, "\(body)") {
        try GeekNewsFeed.parse(data(body))
      }
    }
  }
}
