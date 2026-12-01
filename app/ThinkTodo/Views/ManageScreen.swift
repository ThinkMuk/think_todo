import SwiftUI

/// 관리 탭의 첫 화면: 카테고리와 루틴 두 줄. 각 목록은 이 스택 안으로 밀려 들어간다.
/// 큰 제목 "관리" 아래 카드 하나에 두 줄이 들어간다(오늘 화면과 같은 머리 모양).
struct ManageScreen: View {
  let manage: ManageViewModel

  /// 행 왼쪽 아이콘 칸의 폭. 구분선이 글자 시작에 맞춰 시작하도록 같이 쓴다.
  private static var iconWidth: CGFloat { 28 }

  init(manage: ManageViewModel) {
    self.manage = manage
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      ScrollView {
        SurfaceCard(.surface, padding: 0) {
          VStack(spacing: 0) {
            link("카테고리", systemImage: "folder") { CategoryListView(model: manage) }
            Hairline(leadingInset: DesignTokens.Space.md + Self.iconWidth + DesignTokens.Space.sm)
            link("루틴", systemImage: "repeat") { RoutineListView(model: manage) }
          }
        }
        .padding(DesignTokens.Space.md)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    // 제목은 위 머리글에 크게 있다. 이 글자는 밀려 들어간 목록의 "뒤로" 이름으로만 남기고, iOS 막대에는 비워 둔다.
    .navigationTitle("관리")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .principal) { Text(verbatim: "") } }
    #endif
  }

  private var header: some View {
    HStack {
      Text("관리")
        .font(DesignTokens.Typography.display)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, DesignTokens.Space.md)
    .padding(.top, DesignTokens.Space.sm)
    .padding(.bottom, DesignTokens.Space.xs)
  }

  /// 아이콘 + 이름 + 오른쪽 화살표. 링크는 평평한 스타일로 두어 글자색을 우리 토큰으로 그린다.
  private func link<Destination: View>(
    _ title: String, systemImage: String, @ViewBuilder destination: () -> Destination
  ) -> some View {
    NavigationLink {
      destination()
    } label: {
      HStack(spacing: DesignTokens.Space.sm) {
        Image(systemName: systemImage)
          .font(DesignTokens.Typography.body)
          .foregroundStyle(DesignTokens.Palette.brandBright)
          .frame(width: Self.iconWidth)
          .accessibilityHidden(true)
        Text(title)
          .font(DesignTokens.Typography.body)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
        Spacer(minLength: DesignTokens.Space.sm)
        Image(systemName: "chevron.right")
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textMuted)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, DesignTokens.Space.md)
      .frame(minHeight: DesignTokens.Size.rowMin)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
