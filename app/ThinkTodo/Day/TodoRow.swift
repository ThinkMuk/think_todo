import SwiftUI
import ThinkTodoCore

/// 할 일 한 줄(canvas 위). 왼쪽 체크를 누르면 완료를 토글하고, 나머지를 누르면 상세로 간다(상세는 목록이 건다).
/// 메모가 있으면 제목 오른쪽에 작은 표시가 붙는다. 완료된 제목은 `textSecondary`에 취소선이다(갤러리의 행 견본과 같다).
/// `colorHex`는 그 할 일이 속한 카테고리의 색이다(없으면 미분류 색). `isSelected`면 선택 면을 깐다(맥의 선택 목록).
struct TodoRow: View {
  let todo: Todo
  var colorHex: String?
  var isSelected = false
  let onToggle: () -> Void

  var body: some View {
    ListRowFrame(isSelected: isSelected) {
      // 선택된 행은 체크가 selectedFill 위에 놓이므로 그 면을 기준으로 색을 보정한다.
      CheckToggle(
        isDone: todo.isDone, colorHex: colorHex,
        background: isSelected ? DesignTokens.Palette.Hex.selectedFill : DesignTokens.Palette.Hex.canvas,
        action: onToggle)
    } content: {
      HStack(spacing: DesignTokens.Space.xs) {
        Text(todo.title)
          .font(DesignTokens.Typography.body)
          .foregroundStyle(todo.isDone ? DesignTokens.Palette.textSecondary : DesignTokens.Palette.textPrimary)
          .strikethrough(todo.isDone)
          .lineLimit(2)
        if hasMemo { MemoIndicator() }
      }
    }
  }

  /// 공백뿐인 메모는 메모 없음으로 본다(`DayViewModel`이 저장할 때와 같은 기준).
  private var hasMemo: Bool {
    todo.memo?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
  }
}
