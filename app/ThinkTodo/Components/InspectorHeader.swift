import SwiftUI

/// 맥 오른쪽 상세 칸의 머리. 왼쪽에 작은 이름("할 일"), 오른쪽에 닫기 아이콘 버튼, 아래에 1pt `line` 선.
/// 닫는 동작은 쓰는 쪽이 정한다(이 뷰는 저장하지 않는다). 아래 내용(좌우 여백 md)과 왼쪽·아이콘 오른쪽 끝이 같은 선에 놓인다.
struct InspectorHeader: View {
  private let title: String
  private let onClose: () -> Void

  init(_ title: String = "할 일", onClose: @escaping () -> Void) {
    self.title = title
    self.onClose = onClose
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: DesignTokens.Space.xs) {
        Text(title)
          .font(DesignTokens.Typography.label)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
          .lineLimit(1)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        IconButton(.close, perform: onClose)
      }
      .padding(.leading, DesignTokens.Space.md)
      // 클릭 칸 안의 아이콘 오른쪽 빈 폭만큼 당겨, 아이콘 끝이 아래 내용의 오른쪽 끝(md)과 맞게 한다.
      .padding(.trailing, DesignTokens.Space.md - DesignTokens.Density.current.iconTrailingBleed)
      .padding(.vertical, DesignTokens.Space.xxs)
      Hairline()
    }
  }
}
