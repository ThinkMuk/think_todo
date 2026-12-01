import SwiftUI

/// 입력창 왼쪽의 카테고리 칩: 색 점 + 이름 + 위아래 화살표. 누르면 "미분류"와 카테고리를 고르는 메뉴가 열린다.
/// 보이는 모양은 raised 캡슐(높이 36, 요일 캡슐과 같다), 터치 영역은 44다. 이름이 길면 끝을 말줄임하고 폭은 `maxWidth`를 넘지 않는다.
/// 고른 값이 목록에 없으면(다른 곳에서 지워진 카테고리) "미분류"로 보인다. 목록은 `AddCategory.options`가 정한다.
struct CategoryChip: View {
  /// 칩 전체 폭의 상한. SE(375)에서 오른쪽 입력 칸이 좁아지지 않게 한다.
  static let maxWidth: CGFloat = 128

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
    HStack(spacing: DesignTokens.Space.xxs) {
      Circle()
        .fill(DesignTokens.categoryMarkColor(forHex: chosen.colorHex, on: DesignTokens.Palette.Hex.raised))
        .frame(width: 8, height: 8)
      Text(chosen.name)
        .font(DesignTokens.Typography.label)
        .foregroundStyle(DesignTokens.Palette.textSecondary)
        .lineLimit(1)
        .truncationMode(.tail)
      Image(systemName: "chevron.up.chevron.down")
        .font(DesignTokens.Typography.micro)
        .foregroundStyle(DesignTokens.Palette.textMuted)
    }
    .padding(.horizontal, DesignTokens.Space.sm)
    .frame(height: DesignTokens.Size.controlCompact)
    .background(DesignTokens.Palette.raised, in: Capsule())
    // 이름이 길면 이 폭 안에서 줄어든다. 터치 영역은 높이 44.
    .frame(maxWidth: Self.maxWidth, minHeight: DesignTokens.Size.hitTarget)
    .contentShape(Rectangle())
  }
}
