import SwiftUI

/// 입력 캡슐(`QuickAddField`) 왼쪽의 카테고리 칩: 색 점 + 이름 + 위아래 화살표. 누르면 "미분류"와 카테고리를 고르는 메뉴가 열린다.
/// 자기 면은 없다(입력 캡슐 안에 놓이므로 그 면을 쓴다). 터치 영역은 높이 `Size.hitTarget`(터치 44, 맥 32)이다. 이름이 길면 끝을 말줄임하고 폭은 `maxWidth`를 넘지 않는다.
/// 고른 값이 목록에 없으면(다른 곳에서 지워진 카테고리) "미분류"로 보인다. 목록은 `AddCategory.options`가 정한다.
struct CategoryChip: View {
  /// 칩 전체 폭의 상한. SE(375)에서 오른쪽 입력 칸이 좁아지지 않게 한다.
  static let maxWidth: CGFloat = 144

  private let categories: [TodoCategory]
  @Binding private var selection: UUID?

  init(categories: [TodoCategory], selection: Binding<UUID?>) {
    self.categories = categories
    _selection = selection
  }

  private var chosen: AddCategory.Option { AddCategory.option(for: selection, in: categories) }

  /// 메뉴가 체크할 값. 목록에 없는 id는 미분류로 본다.
  private var menuSelection: Binding<UUID?> {
    Binding(
      get: { AddCategory.resolved(selection, in: categories) },
      set: { selection = $0 })
  }

  var body: some View {
    Menu {
      // 메뉴 안의 `Picker`는 고른 항목에 체크 표시가 붙는 목록으로 그려진다(`CategoryPickerRow`와 같다).
      Picker("카테고리", selection: menuSelection) {
        ForEach(AddCategory.options(from: categories)) { option in
          Text(option.name).tag(option.id)
        }
      }
    } label: {
      label
    }
    .menuOrder(.fixed)
    .menuIndicator(.hidden)
    .buttonStyle(.plain)
    #if os(macOS)
      .menuStyle(.borderlessButton)
    #endif
    .fixedSize(horizontal: true, vertical: false)
    .layoutPriority(1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("카테고리")
    .accessibilityValue(chosen.name)
    // `.ignore`로 묶으면 `Menu`의 버튼 특성이 빠질 수 있어 명시한다.
    .accessibilityAddTraits(.isButton)
  }

  private var label: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      Circle()
        .fill(DesignTokens.categoryMarkColor(forHex: chosen.colorHex, on: DesignTokens.Palette.Hex.raised))
        .frame(width: 8, height: 8)
      Text(chosen.name)
        .font(DesignTokens.Typography.fixedOnMac(.subheadline, size: 13))
        .foregroundStyle(DesignTokens.Palette.textSecondary)
        .lineLimit(1)
        .truncationMode(.tail)
      Image(systemName: "chevron.up.chevron.down")
        .font(DesignTokens.Typography.fixedOnMac(.caption2, size: 11, weight: .medium))
        .foregroundStyle(DesignTokens.Palette.textMuted)
    }
    .padding(.leading, DesignTokens.Space.sm)
    .padding(.trailing, 10)
    // 이름이 길면 이 폭 안에서 줄어든다. 터치 영역은 높이 `Size.hitTarget`(터치 44, 맥 32).
    .frame(maxWidth: Self.maxWidth, minHeight: DesignTokens.Size.hitTarget)
    .contentShape(Rectangle())
  }
}
