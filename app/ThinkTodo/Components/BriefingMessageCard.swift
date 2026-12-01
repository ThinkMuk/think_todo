import SwiftUI

/// 오늘 탭 맨 위의 한 문장 카드. 섹션 개수와 같은 숫자로 만든 문장을 `surface` 카드에 그대로 보인다.
struct BriefingMessageCard: View {
  private let message: String

  init(_ message: String) {
    self.message = message
  }

  var body: some View {
    SurfaceCard(.surface) {
      Text(Self.keepingCountsTogether(message))
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityLabel(message)
    }
  }

  /// 숫자와 바로 뒤 단위("1개") 사이에 줄바꿈이 들지 않게, 그 사이에 보이지 않는 단어 결합자(U+2060)를 넣는다.
  /// 큰 글자에서 "1" / "개 있어요."로 갈라지는 것을 막는다. 문장의 다른 자리는 그대로 줄바꿈된다.
  static func keepingCountsTogether(_ message: String) -> String {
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
