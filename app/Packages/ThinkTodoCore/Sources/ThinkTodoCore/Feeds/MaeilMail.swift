import Foundation

/// 매일메일 공개 저장소(`maeil-mail/maeil-mail-contents`)의 면접 질문 두 갈래.
public enum MaeilTrack: String, Codable, CaseIterable, Sendable {
  case backend
  case frontend

  public var label: String { self == .backend ? "백엔드" : "프론트엔드" }

  /// 파일 이름 접두어(`be-12.md`의 `be`).
  fileprivate var filePrefix: String { self == .backend ? "be" : "fe" }

  private static let rawBase = "https://raw.githubusercontent.com/maeil-mail/maeil-mail-contents/main"
  private static let pageBase = "https://github.com/maeil-mail/maeil-mail-contents/blob/main"

  /// 질문 목록(`toc.md`)의 원문 주소.
  public var tocURL: URL { URL(string: "\(Self.rawBase)/\(rawValue)/toc.md")! }

  /// 질문 한 건의 본문(마크다운) 원문 주소.
  public func contentURL(number: Int) -> URL {
    URL(string: "\(Self.rawBase)/\(rawValue)/contents/\(filePrefix)-\(number).md")!
  }

  /// 사람이 읽는 GitHub 화면 주소(원문 출처 링크용).
  public func sourcePageURL(number: Int) -> URL {
    URL(string: "\(Self.pageBase)/\(rawValue)/contents/\(filePrefix)-\(number).md")!
  }
}

public struct MaeilQuestion: Codable, Equatable, Sendable, Identifiable {
  public var number: Int
  public var title: String

  public var id: Int { number }

  public init(number: Int, title: String) {
    self.number = number
    self.title = title
  }
}

/// 본문 마크다운을 화면에 그리기 쉬운 덩어리로 나눈 것.
public enum MaeilBlock: Codable, Equatable, Sendable {
  case heading(level: Int, text: String)
  case paragraph(String)
  case list(ordered: Bool, items: [String])
  case code(String)
}

/// 매일메일 목차·본문 해석. 가져오기는 호출하는 쪽이 하고, 여기는 글자만 다루는 순수 함수다.
public enum MaeilMail {
  /// 목차 마크다운에서 `[제목](…/be-N.md)` 꼴 링크를 파일 순서대로. 한 줄에 첫 유효 링크만, 같은 번호는 한 번만 쓴다.
  /// 갈래 자신의 접두어(be/fe)가 있으면 그것만, 하나도 없으면 다른 접두어 링크라도 쓴다(프론트엔드 목차 형식은 확인 전이다).
  public static func parseTOC(_ text: String, track: MaeilTrack) -> [MaeilQuestion] {
    var found: [(prefix: String, question: MaeilQuestion)] = []
    for line in text.split(whereSeparator: \.isNewline) {
      if let link = questionLink(in: Array(line)) { found.append(link) }
    }
    let own = found.filter { $0.prefix == track.filePrefix }
    var seen = Set<Int>()
    return (own.isEmpty ? found : own).compactMap { entry in
      seen.insert(entry.question.number).inserted ? entry.question : nil
    }
  }

  /// 오늘의 질문. 목차 배열의 위치로 고른다(번호가 비어 있어도 없는 파일을 가리키지 않는다).
  /// 기준일 2026-01-01이 첫 번째 차례이고, 그 전 날짜도 음수 나머지로 안전하게 돈다.
  public static func todaysQuestion(in questions: [MaeilQuestion], on date: CalendarDate) -> MaeilQuestion? {
    guard !questions.isEmpty else { return nil }
    let base = CalendarDate(year: 2026, month: 1, day: 1)
    let offset = date.daysSinceEpoch - base.daysSinceEpoch
    return questions[CivilCalendar.floorMod(offset, questions.count)]
  }

  /// 본문 마크다운을 덩어리로. 표·그림·HTML·가로줄은 버리고, 강조·링크는 글자만 남긴다.
  public static func parseBody(_ markdown: String) -> [MaeilBlock] {
    MaeilBodyParser.parse(markdown)
  }

  // MARK: 목차

  private static func questionLink(in chars: [Character]) -> (prefix: String, question: MaeilQuestion)? {
    var index = 0
    while index + 1 < chars.count {
      defer { index += 1 }
      guard chars[index] == "]", chars[index + 1] == "(",
        let close = chars[(index + 2)...].firstIndex(of: ")"),
        let file = fileReference(String(chars[(index + 2)..<close])),
        let open = openingBracket(before: index, in: chars)
      else { continue }
      let title = MaeilInline.render(String(chars[(open + 1)..<index])).trimmingCharacters(in: .whitespacesAndNewlines)
      if !title.isEmpty { return (file.prefix, MaeilQuestion(number: file.number, title: title)) }
    }
    return nil
  }

  /// `]`에 짝이 되는 `[`의 자리. 제목 안의 `[가상]` 같은 대괄호는 짝으로 건너뛴다.
  private static func openingBracket(before closeIndex: Int, in chars: [Character]) -> Int? {
    var depth = 0
    var index = closeIndex - 1
    while index >= 0 {
      if chars[index] == "]" {
        depth += 1
      } else if chars[index] == "[" {
        if depth == 0 { return index }
        depth -= 1
      }
      index -= 1
    }
    return nil
  }

  /// 링크 대상의 마지막 경로가 `be-N.md`·`fe-N.md`이면 (접두어, N). `#`·`?` 뒤는 버린다.
  private static func fileReference(_ target: String) -> (prefix: String, number: Int)? {
    var path = target.trimmingCharacters(in: .whitespaces)
    if let cut = path.firstIndex(where: { $0 == "#" || $0 == "?" }) { path = String(path[..<cut]) }
    guard let name = path.split(separator: "/").last, name.hasSuffix(".md") else { return nil }
    let parts = name.dropLast(3).split(separator: "-", omittingEmptySubsequences: false)
    guard parts.count == 2, parts[0] == "be" || parts[0] == "fe",
      !parts[1].isEmpty, parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
      let number = Int(parts[1])
    else { return nil }
    return (String(parts[0]), number)
  }
}

// MARK: - 본문

/// 줄 단위로 읽는 간이 마크다운 해석기. `parse` 안에서만 만들고 쓴다.
private struct MaeilBodyParser {
  private struct OpenList {
    var ordered: Bool
    var baseIndent: Int
    var items: [String]
  }

  private var blocks: [MaeilBlock] = []
  private var paragraph: [String] = []
  private var list: OpenList?

  static func parse(_ markdown: String) -> [MaeilBlock] {
    var parser = MaeilBodyParser()
    parser.run(markdown.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init))
    return parser.blocks
  }

  private mutating func run(_ lines: [String]) {
    var index = 0
    while index < lines.count {
      let line = Self.strippingQuote(lines[index])
      index += 1
      let (indent, text) = Self.splitIndent(line)

      if text.isEmpty {
        flushParagraph()
        continue
      }

      if let fence = Self.fenceOpening(text) {
        flushParagraph()
        flushList()
        var body: [String] = []
        while index < lines.count {  // 닫는 펜스가 없으면 끝까지가 코드다
          let next = lines[index]
          index += 1
          if Self.closes(fence, next) { break }
          body.append(Self.removingIndent(next, upTo: indent))
        }
        while let last = body.last, last.allSatisfy(\.isWhitespace) { body.removeLast() }
        if !body.isEmpty { blocks.append(.code(body.joined(separator: "\n"))) }
        continue
      }

      if let heading = Self.heading(text, indent: indent) {
        flushParagraph()
        flushList()
        if !heading.text.isEmpty { blocks.append(.heading(level: heading.level, text: heading.text)) }
        continue
      }

      if Self.isRule(text) || Self.isTableLine(text) {
        flushParagraph()
        flushList()
        continue
      }

      if let marker = Self.listMarker(text) {
        flushParagraph()
        let item = MaeilInline.render(marker.content).trimmingCharacters(in: .whitespaces)
        if var open = list, indent > open.baseIndent || marker.ordered == open.ordered {
          open.items.append(item)  // 안쪽 항목은 바깥 목록에 평평하게 넣는다
          list = open
        } else {
          flushList()
          list = OpenList(ordered: marker.ordered, baseIndent: indent, items: [item])
        }
        continue
      }

      if Self.isHTMLOnly(text) { continue }

      let cleaned = MaeilInline.render(text).trimmingCharacters(in: .whitespaces)
      if var open = list, indent > open.baseIndent {  // 들여쓴 이어지는 줄은 마지막 항목에 붙인다
        if !cleaned.isEmpty, let last = open.items.indices.last {
          open.items[last] = open.items[last].isEmpty ? cleaned : open.items[last] + " " + cleaned
          list = open
        }
        continue
      }

      flushList()
      if !cleaned.isEmpty { paragraph.append(cleaned) }  // 그림만 있는 줄은 글자가 남지 않아 빠진다
    }
    flushParagraph()
    flushList()
  }

  private mutating func flushParagraph() {
    guard !paragraph.isEmpty else { return }
    blocks.append(.paragraph(paragraph.joined(separator: " ")))
    paragraph = []
  }

  private mutating func flushList() {
    guard let open = list else { return }
    list = nil
    let items = open.items.filter { !$0.isEmpty }
    if !items.isEmpty { blocks.append(.list(ordered: open.ordered, items: items)) }
  }

  // MARK: 줄 판별

  /// 인용(`>`) 표시를 벗긴다. 안쪽 글은 보통 줄처럼 읽는다.
  private static func strippingQuote(_ line: String) -> String {
    var rest = Substring(line)
    while true {
      let trimmed = rest.drop(while: { $0 == " " || $0 == "\t" })
      guard trimmed.first == ">" else { break }
      rest = trimmed.dropFirst()
      if rest.first == " " { rest = rest.dropFirst() }
    }
    return String(rest)
  }

  /// 앞 들여쓰기 칸 수(탭은 4칸)와 앞뒤 공백을 걷어낸 글.
  private static func splitIndent(_ line: String) -> (indent: Int, text: String) {
    var indent = 0
    var rest = Substring(line)
    while let first = rest.first, first == " " || first == "\t" {
      indent += first == "\t" ? 4 : 1
      rest = rest.dropFirst()
    }
    return (indent, String(rest).trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private static func removingIndent(_ line: String, upTo count: Int) -> String {
    var rest = Substring(line)
    var removed = 0
    while removed < count, rest.first == " " {
      rest = rest.dropFirst()
      removed += 1
    }
    return String(rest)
  }

  private static func fenceOpening(_ text: String) -> (marker: Character, length: Int)? {
    guard let first = text.first, first == "`" || first == "~" else { return nil }
    let length = text.prefix(while: { $0 == first }).count
    guard length >= 3 else { return nil }
    if first == "`", text.dropFirst(length).contains("`") { return nil }  // 한 줄 안의 ```코드```는 펜스가 아니다
    return (first, length)
  }

  private static func closes(_ fence: (marker: Character, length: Int), _ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    return trimmed.count >= fence.length && trimmed.allSatisfy { $0 == fence.marker }
  }

  private static func heading(_ text: String, indent: Int) -> (level: Int, text: String)? {
    guard indent <= 3 else { return nil }
    let level = text.prefix(while: { $0 == "#" }).count
    guard (1...6).contains(level) else { return nil }
    let rest = text.dropFirst(level)
    guard rest.isEmpty || rest.first?.isWhitespace == true else { return nil }
    var title = rest.trimmingCharacters(in: .whitespaces)
    let chars = Array(title)
    var end = chars.count
    while end > 0, chars[end - 1] == "#" { end -= 1 }
    if end < chars.count, end == 0 || chars[end - 1].isWhitespace {  // 닫는 `##`
      title = String(chars[..<end]).trimmingCharacters(in: .whitespaces)
    }
    return (level, MaeilInline.render(title).trimmingCharacters(in: .whitespaces))
  }

  /// `---`, `***`, `___`, `* * *` 같은 가로줄.
  private static func isRule(_ text: String) -> Bool {
    let compact = text.filter { $0 != " " && $0 != "\t" }
    guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
    return compact.allSatisfy { $0 == first }
  }

  /// `|`로 시작하는 표 줄과 `--- | ---` 꼴 구분 줄.
  private static func isTableLine(_ text: String) -> Bool {
    if text.hasPrefix("|") { return true }
    return text.contains("|") && text.contains("-") && text.allSatisfy { "|-: ".contains($0) }
  }

  private static func listMarker(_ text: String) -> (ordered: Bool, content: String)? {
    guard let first = text.first else { return nil }
    if "-*+".contains(first) {
      let rest = text.dropFirst()
      guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
      return (false, rest.trimmingCharacters(in: .whitespaces))
    }
    let digits = text.prefix(while: { $0.isASCII && $0.isNumber })
    guard (1...9).contains(digits.count) else { return nil }
    let rest = text.dropFirst(digits.count)
    guard let delimiter = rest.first, delimiter == "." || delimiter == ")" else { return nil }
    let after = rest.dropFirst()
    guard after.isEmpty || after.first == " " || after.first == "\t" else { return nil }
    return (true, after.trimmingCharacters(in: .whitespaces))
  }

  /// 태그(`<img …>`, `<br>`, `</details>`, `<!-- -->`)를 걷어내면 글자가 남지 않는 줄.
  private static func isHTMLOnly(_ text: String) -> Bool {
    guard text.contains("<") else { return false }
    let chars = Array(text)
    var rest = ""
    var index = 0
    while index < chars.count {
      if chars[index] == "<", index + 1 < chars.count,
        chars[index + 1].isLetter || chars[index + 1] == "/" || chars[index + 1] == "!",
        let close = chars[(index + 1)...].firstIndex(of: ">")
      {
        index = close + 1
      } else {
        rest.append(chars[index])
        index += 1
      }
    }
    return rest.trimmingCharacters(in: .whitespaces).isEmpty
  }
}

// MARK: - 줄 안 표시

/// 한 줄 안의 마크다운 표시를 글자만 남기게 푼다. 강조(`**`)·링크는 글자만, 그림은 통째로 뺀다.
/// 코드 조각은 안쪽 글을 그대로 둔다. 기울임(`*`·`_`)은 건드리지 않는다.
private enum MaeilInline {
  /// 겹침 깊이 제한(이상한 입력에서 재귀가 깊어지지 않게).
  private static let maxDepth = 6

  static func render(_ source: String, depth: Int = 0) -> String {
    guard depth < maxDepth else { return source }
    let chars = Array(source)
    var output = ""
    var index = 0
    while index < chars.count {
      let char = chars[index]
      switch char {
      case "\\":
        if index + 1 < chars.count, chars[index + 1].isASCII,
          chars[index + 1].isPunctuation || chars[index + 1].isSymbol
        {
          output.append(chars[index + 1])
          index += 2
        } else {
          output.append(char)
          index += 1
        }
      case "`":
        if let span = codeSpan(chars, at: index) {
          output += span.text
          index = span.end
        } else {  // 닫는 짝이 없으면 백틱을 글자 그대로 둔다
          let run = chars[index...].prefix(while: { $0 == "`" }).count
          output += String(repeating: "`", count: run)
          index += run
        }
      case "!":
        if index + 1 < chars.count, chars[index + 1] == "[", let link = linkSpan(chars, at: index + 1) {
          index = link.end  // 그림은 뺀다
        } else {
          output.append(char)
          index += 1
        }
      case "[":
        if let link = linkSpan(chars, at: index) {
          output += render(String(chars[link.text]), depth: depth + 1)
          index = link.end
        } else {
          output.append(char)
          index += 1
        }
      case "*":
        if let bold = boldSpan(chars, at: index) {
          output += render(String(chars[bold.text]), depth: depth + 1)
          index = bold.end
        } else {
          output.append(char)
          index += 1
        }
      default:
        output.append(char)
        index += 1
      }
    }
    return output
  }

  /// 같은 길이의 백틱 짝 사이 글. 앞뒤에 공백이 하나씩 있고 전부 공백이 아니면 그 공백은 벗긴다.
  private static func codeSpan(_ chars: [Character], at start: Int) -> (text: String, end: Int)? {
    let run = chars[start...].prefix(while: { $0 == "`" }).count
    var index = start + run
    while index < chars.count {
      guard chars[index] == "`" else {
        index += 1
        continue
      }
      let length = chars[index...].prefix(while: { $0 == "`" }).count
      if length == run {
        var content = String(chars[(start + run)..<index])
        if content.count >= 2, content.first == " ", content.last == " ", content.contains(where: { $0 != " " }) {
          content = String(content.dropFirst().dropLast())
        }
        return (content, index + length)
      }
      index += length
    }
    return nil
  }

  /// `[글](주소)`. 글 안의 짝 맞는 대괄호·코드 조각과 주소 안의 짝 맞는 소괄호를 건너뛴다.
  private static func linkSpan(_ chars: [Character], at open: Int) -> (text: Range<Int>, end: Int)? {
    var depth = 0
    var index = open + 1
    var close: Int?
    while index < chars.count {
      let char = chars[index]
      if char == "\\" {
        index += 2
        continue
      }
      if char == "`", let span = codeSpan(chars, at: index) {
        index = span.end
        continue
      }
      if char == "[" {
        depth += 1
      } else if char == "]" {
        if depth == 0 {
          close = index
          break
        }
        depth -= 1
      }
      index += 1
    }
    guard let close, close + 1 < chars.count, chars[close + 1] == "(" else { return nil }
    var parens = 1
    index = close + 2
    while index < chars.count {
      let char = chars[index]
      if char == "\\" {
        index += 2
        continue
      }
      if char == "(" {
        parens += 1
      } else if char == ")" {
        parens -= 1
        if parens == 0 { return ((open + 1)..<close, index + 1) }
      }
      index += 1
    }
    return nil
  }

  /// `**글**`. 여는 쪽 뒤와 닫는 쪽 앞은 공백이 아니어야 하고, 짝이 없으면 별표 그대로 둔다.
  private static func boldSpan(_ chars: [Character], at start: Int) -> (text: Range<Int>, end: Int)? {
    guard start + 2 < chars.count, chars[start + 1] == "*", !chars[start + 2].isWhitespace else { return nil }
    var index = start + 3
    while index + 1 < chars.count {
      if chars[index] == "*", chars[index + 1] == "*", !chars[index - 1].isWhitespace {
        return ((start + 2)..<index, index + 2)
      }
      index += 1
    }
    return nil
  }
}
