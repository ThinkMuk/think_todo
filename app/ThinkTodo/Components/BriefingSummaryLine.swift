import SwiftUI

/// 오늘 탭 맨 위의 한 줄 요약. 섹션 개수와 같은 숫자로 만든 문장을 면 없이 canvas 위에 바로 놓는다.
/// 왼쪽의 가는 강조 막대가 머리글·제목과 같은 선에 서고, 숫자와 단위("2개")만 또렷하게, 나머지는 한 단계 흐리게 보인다.
/// 둥근 면에 담으면 입력창이나 버튼처럼 읽히고 글이 다른 줄보다 안으로 들어가므로 면을 쓰지 않는다.
struct BriefingSummaryLine: View {
  /// 강조 막대의 굵기.
  private static var barWidth: CGFloat { 3 }

  private let message: String

  init(_ message: String) {
    self.message = message
  }

  var body: some View {
    Self.segments(message)
      .reduce(Text(verbatim: "")) { line, segment in
        line
          + Text(verbatim: segment.text)
          .font(segment.isCount ? DesignTokens.Typography.bodyStrong : DesignTokens.Typography.body)
          .foregroundColor(segment.isCount ? DesignTokens.Palette.textPrimary : DesignTokens.Palette.textSecondary)
      }
      .fixedSize(horizontal: false, vertical: true)
      .padding(.leading, Self.barWidth + DesignTokens.Space.sm)
      .padding(.vertical, DesignTokens.Space.xxs)
      .frame(maxWidth: .infinity, alignment: .leading)
      // 막대는 글의 높이를 따라간다(큰 글자에서 여러 줄이 되어도 같이 길어진다).
      .overlay(alignment: .leading) {
        Capsule()
          .fill(DesignTokens.Palette.brandBright)
          .frame(width: Self.barWidth)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(message)
  }

  /// 문장의 한 토막. `isCount`면 숫자와 바로 뒤 단위("11개")다.
  struct Segment: Equatable {
    let text: String
    let isCount: Bool
  }

  /// 줄바꿈 방지를 넣은 문장을 "숫자+단위"와 그 밖의 글로 나눈다. 단위는 숫자 바로 뒤의 글자 하나다.
  nonisolated static func segments(_ message: String) -> [Segment] {
    var result: [Segment] = []
    var plain = ""
    var count = ""
    func flush(_ text: inout String, isCount: Bool) {
      guard !text.isEmpty else { return }
      result.append(Segment(text: text, isCount: isCount))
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
