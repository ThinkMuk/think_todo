import SwiftUI

/// 입력 캡슐(`QuickAddField`) 왼쪽의 카테고리 칩: 색 점 + 이름 + 위아래 화살표. 누르면 "미분류"와 카테고리를 고르는 메뉴가 열린다(맥은 목록이 첫 단계에 바로 펼쳐진다).
/// 자기 면은 없다(입력 캡슐 안에 놓이므로 그 면을 쓴다). 터치 영역은 높이 `Size.hitTarget`(터치 44, 맥 32)이다. 이름이 길면 끝을 말줄임하고 폭은 `maxWidth`를 넘지 않는다.
/// 고른 값이 목록에 없으면(다른 곳에서 지워진 카테고리) "미분류"로 보인다. 목록은 `AddCategory.options`가 정한다.
struct CategoryChip: View {
  /// 칩 전체 폭의 상한. SE(375)에서 오른쪽 입력 칸이 좁아지지 않게 한다.
  static let maxWidth: CGFloat = 144

  private let categories: [TodoCategory]
  @Binding private var selection: UUID?
  /// 점이 놓이는 면의 색(점 색을 이 면 기준으로 보정한다). 기본은 입력 캡슐의 `raised`, 카드·시트 면(`surface`) 위에 놓으면 그 면을 넘긴다.
  private let dotBackground: UInt32

  init(
    categories: [TodoCategory], selection: Binding<UUID?>, dotBackground: UInt32 = DesignTokens.Palette.Hex.raised
  ) {
    self.categories = categories
    _selection = selection
    self.dotBackground = dotBackground
  }

  private var chosen: AddCategory.Option { AddCategory.option(for: selection, in: categories) }

  /// 색 점 지름(터치 8, 맥 10).
  static var dotSize: CGFloat {
    #if os(macOS)
      10
    #else
      8
    #endif
  }

  /// 칩 안쪽 오른쪽 여백(터치 10, 맥 12).
  static var trailingPadding: CGFloat {
    #if os(macOS)
      12
    #else
      10
    #endif
  }

  var body: some View {
    Menu {
      menuContent
    } label: {
      label
    }
    .menuOrder(.fixed)
    .menuIndicator(.hidden)
    .buttonStyle(.plain)
    #if os(macOS)
      // `.borderlessButton`은 라벨에서 글자와 그림만 남기고 색 점(도형)을 버린다. `.button` + `.plain`은 라벨을 그린 그대로 보인다.
      .menuStyle(.button)
    #endif
    .fixedSize(horizontal: true, vertical: false)
    .layoutPriority(1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("카테고리")
    .accessibilityValue(chosen.name)
    // `.ignore`로 묶으면 `Menu`의 버튼 특성이 빠질 수 있어 명시한다.
    .accessibilityAddTraits(.isButton)
  }

  /// 메뉴 항목. iOS는 `Picker`가 고른 항목에 체크 표시가 붙는 목록으로 그려진다(`CategoryPickerRow`와 같다).
  /// 맥은 메뉴 안의 `Picker`를 하위 메뉴로 그려 두 번 눌러야 해서, 항목을 `Button`으로 바로 펼친다(고른 항목에 체크, 제목 줄 없음).
  @ViewBuilder
  private var menuContent: some View {
    #if os(macOS)
      ForEach(AddCategory.menuItems(from: categories, selection: selection)) { item in
        Button {
          selection = item.option.id
        } label: {
          if item.isChecked {
            Label(item.option.name, systemImage: "checkmark")
          } else {
            Text(item.option.name)
          }
        }
      }
    #else
      Picker("카테고리", selection: menuSelection) {
        ForEach(AddCategory.options(from: categories)) { option in
          Text(option.name).tag(option.id)
        }
      }
    #endif
  }

  #if !os(macOS)
    /// 메뉴가 체크할 값. 목록에 없는 id는 미분류로 본다.
    private var menuSelection: Binding<UUID?> {
      Binding(
        get: { AddCategory.resolved(selection, in: categories) },
        set: { selection = $0 })
    }
  #endif

  private var label: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      Circle()
        .fill(DesignTokens.categoryMarkColor(forHex: chosen.colorHex, on: dotBackground))
        .frame(width: Self.dotSize, height: Self.dotSize)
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
    .padding(.trailing, Self.trailingPadding)
    // 이름이 길면 이 폭 안에서 줄어든다. 터치 영역은 높이 `Size.hitTarget`(터치 44, 맥 32).
    .frame(maxWidth: Self.maxWidth, minHeight: DesignTokens.Size.hitTarget)
    .contentShape(Rectangle())
  }
}
