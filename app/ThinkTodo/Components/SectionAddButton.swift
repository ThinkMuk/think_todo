import SwiftUI

/// 섹션 머리글 오른쪽의 + 버튼. 아이콘만 있고(보이는 글자 없음) 터치 영역은 44(맥 32)다. 맥에서 호버하면 `IconButton`의 호버 원이 뜬다.
/// `CategorySectionHeader` 옆에 `HStack(spacing: 0)`으로 나란히 둔다. 머리글 안에 넣으면 머리글의 접근성 묶음에 가려진다.
/// `isVisible`이 false여도 자리는 그대로 둔다(순서 편집 중에 머리글 높이와 `완료/전체` 위치가 흔들리지 않게).
/// 그때는 보이지도, 눌리지도, 읽히지도 않는다.
struct SectionAddButton: View {
  /// 클릭 칸 안에서 + 글리프의 오른쪽 빈 폭(터치 44 칸에서 14). 그만큼 오른쪽으로 당겨야 아이콘 끝이 행 내용의 오른쪽 끝과 맞는다.
  static var trailingBleed: CGFloat { DesignTokens.Density.current.iconTrailingBleed }

  private let categoryName: String?
  private let isVisible: Bool
  private let action: () -> Void

  /// `categoryName`이 nil이면 미분류 섹션이다.
  init(categoryName: String?, isVisible: Bool = true, action: @escaping () -> Void) {
    self.categoryName = categoryName
    self.isVisible = isVisible
    self.action = action
  }

  var body: some View {
    IconButton(
      systemName: AppAction.add.symbolName,
      accessibilityLabel: AddCategory.sectionAddLabel(categoryName: categoryName),
      perform: action
    )
    .opacity(isVisible ? 1 : 0)
    .allowsHitTesting(isVisible)
    .accessibilityHidden(!isVisible)
    .padding(.trailing, -Self.trailingBleed)
  }
}
