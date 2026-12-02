import Foundation

/// GeekNews의 Atom 피드(`news.hada.io/rss/news`) 해석. 제목과 올라온 때만 쓴다(점수·댓글 수는 피드에 없다).
/// 피드의 `link`는 추적 파라미터가 붙은 GeekNews 글 페이지라서, 깨끗한 `id` 주소를 열 주소로 쓴다.
public enum GeekNewsFeed {
  public static let feedURL = URL(string: "https://news.hada.io/rss/news")!

  /// `<entry>`의 title·id·published(없으면 updated)를 읽어 앞의 `limit`개. 피드 모양이 아니면 던진다.
  /// 제목이 비었거나 `id`가 `https://news.hada.io/topic?id=N` 꼴이 아닌 항목, 이미 나온 글은 건너뛴다.
  public static func parse(_ data: Data, limit: Int = 10) throws -> [FeedItem] {
    let collector = AtomEntryCollector()
    let parser = XMLParser(data: data)
    parser.shouldProcessNamespaces = true
    parser.delegate = collector
    guard parser.parse(), collector.rootName == "feed" else { throw FeedParseError.malformed }

    var seen = Set<Int>()
    var items: [FeedItem] = []
    for entry in collector.entries {
      guard items.count < max(0, limit) else { break }
      guard let title = entry.title, !title.isEmpty,
        let topic = topicNumber(fromID: entry.id),
        seen.insert(topic).inserted,
        let url = URL(string: "https://news.hada.io/topic?id=\(topic)")
      else { continue }
      items.append(
        FeedItem(
          id: String(topic), title: title, url: url,
          publishedAt: date(entry.published) ?? date(entry.updated)))
    }
    return items
  }

  /// `https://news.hada.io/topic?id=N`에서 N. 호스트·경로·스킴이 다르거나 N이 숫자가 아니면 nil.
  private static func topicNumber(fromID text: String?) -> Int? {
    guard let text, let components = URLComponents(string: text),
      components.scheme == "https", components.host == "news.hada.io", components.path == "/topic",
      let value = components.queryItems?.first(where: { $0.name == "id" })?.value,
      !value.isEmpty, value.allSatisfy(\.isASCII), value.allSatisfy(\.isNumber),
      let number = Int(value)
    else { return nil }
    return number
  }

  private static func date(_ text: String?) -> Date? {
    guard let text, !text.isEmpty else { return nil }
    let plain = ISO8601DateFormatter()
    if let date = plain.date(from: text) { return date }
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return fractional.date(from: text)
  }
}

private struct AtomEntry {
  var title: String?
  var id: String?
  var published: String?
  var updated: String?
}

/// `<feed>` 바로 아래 `<entry>`의 직계 자식(title, id, published, updated)만 모으는 델리게이트.
/// `parse` 안에서만 만들고 쓰므로 스레드 사이를 건너지 않는다.
private final class AtomEntryCollector: NSObject, XMLParserDelegate {
  private(set) var rootName: String?
  private(set) var entries: [AtomEntry] = []

  private var path: [String] = []
  private var current: AtomEntry?
  private var capturing = false
  private var buffer = ""

  private static let captured: Set<String> = ["title", "id", "published", "updated"]

  func parser(
    _ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]
  ) {
    if path.isEmpty { rootName = elementName }
    path.append(elementName)
    if path.count == 2, rootName == "feed", elementName == "entry" {
      current = AtomEntry()
    } else if path.count == 3, current != nil, Self.captured.contains(elementName) {
      capturing = true
      buffer = ""
    }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    if capturing { buffer += string }
  }

  func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
    if capturing { buffer += String(decoding: CDATABlock, as: UTF8.self) }
  }

  func parser(
    _ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?
  ) {
    if capturing, path.count == 3 {
      let text = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
      switch elementName {
      case "title": current?.title = text
      case "id": current?.id = text
      case "published": current?.published = text
      case "updated": current?.updated = text
      default: break
      }
      capturing = false
    } else if path.count == 2, elementName == "entry", let finished = current {
      entries.append(finished)
      current = nil
    }
    path.removeLast()
  }
}
