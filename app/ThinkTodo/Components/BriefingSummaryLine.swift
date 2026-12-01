import SwiftUI

/// 오늘 탭 맨 위의 한 줄 요약. 섹션 개수와 같은 숫자로 만든 문장을 면도 막대도 없이 canvas 위에 바로 놓는다.
/// 꾸밈은 글자만으로 한다: 문장은 본문보다 한 단계 크고 흐리게, 숫자와 단위("2개")는 굵게 하고 뜻에 따라 색을 달리한다
/// (오늘 남은 수는 초록, 밀린 수는 노랑, 루틴 후보 수는 흰색).
struct BriefingSummaryLine: View {
  private let message: String

  init(_ message: String) {
    self.message = message
  }

  var body: some View {
    Self.segments(message)
      .reduce(Text(verbatim: "")) { line, segment in
        line
          + Text(verbatim: segment.text)
          .font(segment.kind == .plain ? DesignTokens.Typography.lead : DesignTokens.Typography.leadStrong)
          .foregroundColor(Self.color(segment.kind))
      }
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(message)
  }

  private static func color(_ kind: Segment.Kind) -> Color {
    switch kind {
    case .plain: DesignTokens.Palette.textSecondary
    case .remaining: DesignTokens.Palette.brandBright
    case .overdue: DesignTokens.Palette.highlight
    case .candidate: DesignTokens.Palette.textPrimary
    }
  }

  /// 문장의 한 토막. `kind`가 `.plain`이 아니면 숫자와 바로 뒤 단위("11개")이고, 무엇을 센 수인지를 담는다.
  struct Segment: Equatable {
    enum Kind: Equatable {
      case plain
      /// 오늘 남은 일의 수.
      case remaining
      /// 밀린 일의 수.
      case overdue
      /// 루틴 후보의 수.
      case candidate
    }

    let text: String
    let kind: Kind
  }

  /// 숫자 바로 앞의 글을 보고 무엇을 센 수인지 정한다. 문장은 `TodayBriefing.message`가 만든다.
  private nonisolated static func countKind(after plain: String) -> Segment.Kind {
    if plain.hasSuffix("밀린 일이 ") { return .overdue }
    if plain.hasSuffix("루틴 후보가 ") { return .candidate }
    return .remaining
  }

  /// 줄바꿈 방지를 넣은 문장을 "숫자+단위"와 그 밖의 글로 나눈다. 단위는 숫자 바로 뒤의 글자 하나다.
  nonisolated static func segments(_ message: String) -> [Segment] {
    var result: [Segment] = []
    var plain = ""
    var count = ""
    var countKind = Segment.Kind.remaining
    func flush(_ text: inout String, isCount: Bool) {
      guard !text.isEmpty else { return }
      if !isCount { countKind = Self.countKind(after: text) }
      result.append(Segment(text: text, kind: isCount ? countKind : .plain))
      text = ""
    }
    var takesUnit = false
    for character in keepingCountsTogether(message) {
      if character.isNumber {
        flush(&plain, isCount: false)
        count.append(character)
        takesUnit = true
      } else if takesUnit, character == "\u{2060}" {
        count.append(character)
      } else if takesUnit, count.hasSuffix("\u{2060}") {
        count.append(character)
        takesUnit = false
        flush(&count, isCount: true)
      } else {
        takesUnit = false
        flush(&count, isCount: true)
        plain.append(character)
      }
    }
    flush(&count, isCount: true)
    flush(&plain, isCount: false)
    return result
  }

  /// 숫자와 바로 뒤 단위("1개") 사이에 줄바꿈이 들지 않게, 그 사이에 보이지 않는 단어 결합자(U+2060)를 넣는다.
  /// 큰 글자에서 "1" / "개 있어요."로 갈라지는 것을 막는다. 문장의 다른 자리는 그대로 줄바꿈된다.
  nonisolated static func keepingCountsTogether(_ message: String) -> String {
    var result = ""
    var previous: Character?
    for character in message {
      if let previous, previous.isNumber, !character.isNumber, !character.isWhitespace {
        result.append("\u{2060}")
      }
      result.append(character)
      previous = character
    }
    return result
  }
}
