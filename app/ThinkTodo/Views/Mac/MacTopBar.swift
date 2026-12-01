#if os(macOS)
  import SwiftUI

  /// 창 맨 위 줄: 왼쪽에 앱 이름, 오른쪽에 카테고리·루틴·설정 아이콘 버튼과 알약 "새 할 일".
  /// 아이콘은 본문을 관리 화면으로 바꾼다(`MacPane`). "새 할 일"은 ⌘N과 같은 빠른 메모를 연다.
  struct MacTopBar: View {
    let pane: MacPane
    let onShow: (MacPane) -> Void
    let onNewTodo: () -> Void

    var body: some View {
      HStack(spacing: DesignTokens.Space.xs) {
        Text("ThinkTodo")
          .font(DesignTokens.Typography.heading)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: DesignTokens.Space.md)
        paneButton("folder", label: "카테고리", target: .categories)
        paneButton("repeat", label: "루틴", target: .routines)
        paneButton("gearshape", label: "설정", target: .settings)
        Button(action: onNewTodo) {
          Label("새 할 일", systemImage: "plus")
        }
        .buttonStyle(.app(.primary, size: .medium))
        .padding(.leading, DesignTokens.Space.xxs)
      }
      .padding(.horizontal, DesignTokens.Space.md)
      .padding(.vertical, DesignTokens.Space.xs)
    }

    /// 지금 열린 관리 화면의 아이콘은 `brand` 톤으로 알린다.
    private func paneButton(_ systemName: String, label: String, target: MacPane) -> some View {
      IconButton(systemName: systemName, accessibilityLabel: label, tone: pane == target ? .brand : .neutral) {
        onShow(target)
      }
    }
  }
#endif
