#if os(macOS)
  import SwiftUI

  /// 창 맨 위 줄: 왼쪽에 앱 이름, 오른쪽에 카테고리·루틴·설정 아이콘 버튼과 알약 "새 할 일".
  /// 아이콘은 그 관리 화면을 창 위의 모달 시트로 연다(`MacModal`). "새 할 일"은 ⌘N과 같은 빠른 메모를 연다.
  struct MacTopBar: View {
    /// 지금 열려 있는 모달. 그 아이콘이 `brand` 톤이 된다.
    let modal: MacModal?
    let onShow: (MacModal) -> Void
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
        paneButton("gearshape", label: "설정", target: .settings(focus: nil))
        Button(action: onNewTodo) {
          Label("새 할 일", systemImage: "plus")
        }
        .buttonStyle(.app(.primary, size: .medium))
        .padding(.leading, DesignTokens.Space.xxs)
      }
      .padding(.horizontal, DesignTokens.Space.md)
      .padding(.vertical, DesignTokens.Space.xs)
    }

    /// 지금 열린 모달의 아이콘은 `brand` 톤으로 알린다.
    private func paneButton(_ systemName: String, label: String, target: MacModal) -> some View {
      IconButton(
        systemName: systemName, accessibilityLabel: label, tone: MacModal.iconTone(open: modal, target: target)
      ) {
        onShow(target)
      }
    }
  }
#endif
