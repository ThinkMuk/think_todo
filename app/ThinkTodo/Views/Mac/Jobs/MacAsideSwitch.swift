#if os(macOS)
  import SwiftUI

  /// 좁은 창의 곁 칸. 위에 `[읽을거리 | 채용]` 스위치가 있고 그 아래에 고른 칸이 들어선다.
  /// 고른 쪽은 설정 묶음(`screens.defaults`)에 기억해 다음에 열어도 그대로다. 테스트는 버리는 묶음을 쓴다.
  struct MacAsideSwitch: View {
    let screens: AppScreens
    let onOpenSettings: () -> Void

    @AppStorage private var side: AsideSide

    init(screens: AppScreens, onOpenSettings: @escaping () -> Void) {
      self.screens = screens
      self.onOpenSettings = onOpenSettings
      _side = AppStorage(wrappedValue: .reading, AsideSide.storageKey, store: screens.defaults)
    }

    var body: some View {
      VStack(spacing: DesignTokens.Space.xs) {
        AsideSwitchTabs(selection: $side)
        switch side {
        case .reading:
          ReadingColumn(screens: screens)
        case .jobs:
          JobsColumn(screens: screens, onOpenSettings: onOpenSettings)
        }
      }
    }
  }

  /// `[읽을거리 | 채용]`: 옅은 바탕 위에 고른 쪽만 면(surface)으로 떠오른다. 고른 쪽에 선택 특성이 붙는다.
  private struct AsideSwitchTabs: View {
    @Binding var selection: AsideSide

    var body: some View {
      HStack(spacing: 0) {
        ForEach(AsideSide.allCases) { side in
          let isSelected = side == selection
          Button {
            selection = side
          } label: {
            Text(side.title)
              .font(DesignTokens.Typography.label)
              .foregroundStyle(isSelected ? DesignTokens.Palette.textPrimary : DesignTokens.Palette.textSecondary)
              .lineLimit(1)
              .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.controlCompact - 4)
              .background(
                isSelected ? DesignTokens.Palette.surface : .clear,
                in: RoundedRectangle(cornerRadius: DesignTokens.Radius.chip - 2)
              )
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(side.title)
          .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
      }
      .padding(2)
      .background(DesignTokens.Palette.raised, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.chip))
    }
  }
#endif
