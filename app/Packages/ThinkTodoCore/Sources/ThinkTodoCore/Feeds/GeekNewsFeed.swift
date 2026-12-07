import Foundation

/// GeekNews 첫 화면(`news.hada.io/`) 해석. 공식 Atom 피드는 최신순이고 점수가 없어서, 순위·점수·댓글 수가 있는 첫 화면을 읽는다.
/// 첫 화면은 사이트가 매긴 순위대로 20줄이다. 문서로 약속된 형식이 아니라서 모양이 바뀌면 읽지 못한다(그때는 던진다).
public enum GeekNewsFeed {
  public static let frontPageURL = URL(string: "https://news.hada.io/")!

  /// 첫 화면의 글을 사이트 순위대로 돌려준다. 글 줄이 하나도 없으면 던진다(차단 안내나 점검 화면이 빈 목록으로 읽히지 않게).
  /// 번호나 제목이 없는 줄, 이미 나온 글은 건너뛴다. 열 주소는 글 번호로 만든 GeekNews 글 페이지다(제목의 링크는 바깥 원문일 수 있다).
  public static func parseFrontPage(_ data: Data) throws -> [FeedItem] {
    let html = String(decoding: data, as: UTF8.self)
    let starts = html.ranges(of: rowStart).map(\.lowerBound)
    var seen = Set<Int>()
    var items: [FeedItem] = []
    for (index, start) in starts.enumerated() {
      let end = index + 1 < starts.count ? starts[index + 1] : html.endIndex
      let row = html[start..<end]
      guard let topic = capture(#"data-topic-state-id=['"]?(\d+)"#, in: row).flatMap({ Int($0) }),
        let rawTitle = capture(#"(?s)<h2[^>]*topic-title-heading[^>]*>(.*?)</h2>"#, in: row),
        case let title = plainText(rawTitle), !title.isEmpty,
        seen.insert(topic).inserted,
        let url = URL(string: "https://news.hada.io/topic?id=\(topic)")
      else { continue }
      items.append(
        FeedItem(
          id: String(topic), title: title, url: url,
          score: capture(#"<span[^>]*\bid=['"]?tp\d+['"]?[^>]*>\s*(\d+)\s*</span>"#, in: row).flatMap { Int($0) },
          comments: capture(#"data-topic-comment-count=['"]?(\d+)"#, in: row).flatMap { Int($0) },
          publishedAt: capture(#"<time[^>]*\bdatetime=['"]([^'"]+)['"]"#, in: row).flatMap(date)))
    }
    guard !items.isEmpty else { throw FeedParseError.malformed }
    return items
  }

  /// 오늘 올라온 글을 점수가 높은 순으로 앞에 두고(같은 점수는 사이트 순위대로), `limit`개가 안 되면 나머지를 사이트 순위대로 채운다.
  /// "오늘"은 `calendar`의 날짜로 `now`와 같은 날이다. 올라온 때를 모르는 글은 오늘 글로 치지 않는다.
  public static func popularToday(
    _ ranked: [FeedItem], now: Date, calendar: Calendar = .current, limit: Int = 10
  ) -> [FeedItem] {
    let indexed = Array(ranked.enumerated())
    func isToday(_ item: FeedItem) -> Bool {
      item.publishedAt.map { calendar.isDate($0, inSameDayAs: now) } ?? false
    }
    let today = indexed.filter { isToday($0.element) }.sorted {
      let (left, right) = ($0.element.score ?? 0, $1.element.score ?? 0)
      return left != right ? left > right : $0.offset < $1.offset
    }
    let rest = indexed.filter { !isToday($0.element) }
    return (today + rest).prefix(max(0, limit)).map(\.element)
  }

  /// 글 한 줄이 시작하는 자리(`class='topic_row'`).
  private static var rowStart: Regex<Substring> { #/class=['"]?topic_row['"]?[\s>]/# }

  private static func capture(_ pattern: String, in text: Substring) -> String? {
    guard let regex = try? Regex(pattern), let match = text.firstMatch(of: regex), match.output.count > 1,
      let found = match.output[1].substring
    else { return nil }
    return String(found)
  }

  /// 태그를 걷고 문자 참조를 푼 뒤, 이어진 공백을 하나로 줄인다.
  private static func plainText(_ html: String) -> String {
    let withoutTags = html.replacing(#/<[^>]*>/#, with: "")
    let decoded = withoutTags.replacing(#/&(#[xX][0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);/#) { match in
      character(for: String(match.output.1)) ?? String(match.output.0)
    }
    return decoded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  /// `amp`, `#39`, `#x27` 같은 문자 참조의 글자. 모르는 이름이면 nil(원래 글 그대로 둔다).
  private static func character(for reference: String) -> String? {
    switch reference {
    case "amp": return "&"
    case "lt": return "<"
    case "gt": return ">"
    case "quot": return "\""
    case "apos": return "'"
    case "nbsp": return " "
    default:
      guard reference.hasPrefix("#") else { return nil }
      let digits = reference.dropFirst()
      let code = digits.hasPrefix("x") || digits.hasPrefix("X") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
      return code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
    }
  }

  private static func date(_ text: String) -> Date? {
    let plain = ISO8601DateFormatter()
    if let date = plain.date(from: text) { return date }
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: text)
  }
}
