import SwiftUI

// 내비게이션(탭 바·사이드바) 강조 규칙.
// - 앱 루트에 `.tint(DesignTokens.Palette.navTint)`를 건다. 고른 탭·사이드바 항목의 아이콘과 글자가 이 색을 따른다.
// - `brand`(#43654B)는 다크 바탕에서 2.7:1이라 글자·아이콘·선택 표시에 쓰지 않는다. 버튼 같은 꽉 찬 면에만 쓴다.
// - 노랑 `highlight`는 탭 바와 사이드바에 쓰지 않는다. 오늘 표시와 배지 전용이다.

extension View {
  /// iOS 내비게이션 막대를 늘 canvas 색으로 채운다. 스크롤 내용이 막대 아래로 올라가도 시스템의 반투명 막대 뒤로 행이 비치지 않는다.
  /// 막대를 쓰는 화면마다 화면 쪽에 건다(스택 바깥에 거는 것은 이 화면들에서 먹지 않았다). 맥에서는 아무것도 하지 않는다.
  func canvasNavigationBar() -> some View {
    #if os(iOS)
      toolbarBackground(DesignTokens.Palette.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    #else
      self
    #endif
  }
}

/// 사이드바 행. 고르면 selectedFill 면 + brandBright 아이콘 + textPrimary 굵은 글자, 아니면 textSecondary.
/// 맥에서 고르지 않은 행에 포인터가 올라오면 옅은 호버 면이 뜬다(고른 행은 자기 면이 있어 뜨지 않는다). 행 높이는 `Size.hitTarget`(터치 44, 맥 30).
struct SidebarRowLabel: View {
  private let title: String
  private let systemImage: String
  private let isSelected: Bool
  private let forcedHover: Bool

  /// `forcedHover`는 갤러리가 호버 모양을 정지 그림으로 보일 때만 켠다.
  init(_ title: String, systemImage: String, isSelected: Bool, forcedHover: Bool = false) {
    self.title = title
    self.systemImage = systemImage
    self.isSelected = isSelected
    self.forcedHover = forcedHover
  }

  var body: some View {
    HStack(spacing: DesignTokens.Space.sm) {
      Image(systemName: systemImage)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(isSelected ? DesignTokens.Palette.brandBright : DesignTokens.Palette.textSecondary)
        // 아이콘마다 너비가 달라도 글자 시작선이 맞게 한다(터치 24, 맥 21).
        .frame(width: DesignTokens.Size.iconGlyph + 8)
      Text(title)
        .font(isSelected ? DesignTokens.Typography.bodyStrong : DesignTokens.Typography.body)
        .foregroundStyle(isSelected ? DesignTokens.Palette.textPrimary : DesignTokens.Palette.textSecondary)
        .lineLimit(1)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, DesignTokens.Space.sm)
    .frame(minHeight: DesignTokens.Size.hitTarget)
    .background(
      isSelected ? DesignTokens.Palette.selectedFill : Color.clear,
      in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control)
    )
    .contentShape(Rectangle())
    .hoverHighlight(isEnabled: !isSelected, forced: forcedHover)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// 탭 바 강조 규칙을 보이는 본보기(실제 TabView가 아니다). 고른 탭은 brandBright, 나머지는 textMuted.
struct TabBarSample: View {
  private struct Item: Identifiable {
    let title: String
    let systemImage: String
    var id: String { title }
  }

  private static let items = [
    Item(title: "오늘", systemImage: "checklist"),
    Item(title: "달력", systemImage: "calendar"),
    Item(title: "관리", systemImage: "folder"),
    Item(title: "설정", systemImage: "gearshape"),
  ]

  private let selected: Int

  init(selected: Int) {
    self.selected = selected
  }

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(Self.items.enumerated()), id: \.element.id) { index, item in
        let isSelected = index == selected
        VStack(spacing: DesignTokens.Space.xxs) {
          Image(systemName: item.systemImage)
            .font(DesignTokens.Typography.heading)
          Text(item.title)
            .font(DesignTokens.Typography.micro)
        }
        .foregroundStyle(isSelected ? DesignTokens.Palette.brandBright : DesignTokens.Palette.textMuted)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hitTarget)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
    .padding(.vertical, DesignTokens.Space.xs)
    .background(DesignTokens.Palette.surface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
  }
}
