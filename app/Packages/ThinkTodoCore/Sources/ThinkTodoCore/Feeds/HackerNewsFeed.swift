import Foundation

/// Hacker News 공식 API(`hacker-news.firebaseio.com/v0`)의 주소와 응답 해석. 키·로그인이 없다.
/// 상위 글 목록 1번에 글마다 1번씩 요청하므로, 요청은 호출하는 쪽이 보낸다(여기는 순수 함수뿐이다).
public enum HackerNewsFeed {
  public static let topStoriesURL = URL(string: "https://hacker-news.firebaseio.com/v0/topstories.json")!

  public static func itemURL(id: Int) -> URL {
    URL(string: "https://hacker-news.firebaseio.com/v0/item/\(id).json")!
  }

  /// HN의 글 페이지(댓글 보는 곳). `url`이 없는 글(Ask HN 등)은 이 주소를 연다.
  public static func discussionURL(id: Int) -> URL {
    URL(string: "https://news.ycombinator.com/item?id=\(id)")!
  }

  /// `topstories.json`(글 번호 배열)에서 앞의 `limit`개. 배열이 아니면 던진다. 숫자가 아닌 칸은 건너뛴다.
  public static func parseTopStories(_ data: Data, limit: Int = 10) throws -> [Int] {
    guard let array = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else {
      throw FeedParseError.malformed
    }
    return Array(array.compactMap { FeedJSON.int($0) }.prefix(max(0, limit)))
  }

  /// `item/{id}.json` 한 건. 글(`type == "story"`)이고 제목이 있고 지워지지 않은 것만 돌려준다.
  /// 없는 글은 본문이 `null`로 오고, 그것도 nil이다. 원문 `url`이 없거나 http(s)가 아니면 HN 글 페이지를 연다.
  public static func parseItem(_ data: Data) -> FeedItem? {
    guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
      object["type"] as? String == "story",
      (object["deleted"] as? Bool) != true, (object["dead"] as? Bool) != true,
      let id = FeedJSON.int(object["id"]),
      let title = FeedJSON.string(object["title"])
    else { return nil }
    let original = (object["url"] as? String).flatMap { URL(string: $0) }
    return FeedItem(
      id: String(id), title: title,
      url: FeedLink.openable(original) ?? discussionURL(id: id),
      score: FeedJSON.int(object["score"]), comments: FeedJSON.int(object["descendants"]),
      publishedAt: FeedJSON.date(unixSeconds: object["time"]))
  }
}
