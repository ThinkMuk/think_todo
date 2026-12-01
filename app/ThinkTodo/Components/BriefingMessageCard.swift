import SwiftUI

/// 오늘 탭 맨 위의 한 문장 카드. 섹션 개수와 같은 숫자로 만든 문장을 `surface` 카드에 그대로 보인다.
struct BriefingMessageCard: View {
  private let message: String

  init(_ message: String) {
    self.message = message
  }

  var body: some View {
    SurfaceCard(.surface) {
      Text(message)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
