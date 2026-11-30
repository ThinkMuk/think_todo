import SwiftUI
import ThinkTodoCore

/// 할 일 한 줄. 왼쪽 원을 누르면 완료를 토글하고, 나머지를 누르면 상세로 간다(상세는 목록의 `NavigationLink`가 건다).
struct TodoRow: View {
  let todo: Todo
  let onToggle: () -> Void

  var body: some View {
    HStack(spacing: DesignTokens.Spacing.small) {
      Button(action: onToggle) {
        Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(todo.isDone ? DesignTokens.done : Color.secondary)
          .imageScale(.large)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(todo.isDone ? "완료 해제" : "완료")

      Text(todo.title)
        .strikethrough(todo.isDone)
        .foregroundStyle(todo.isDone ? Color.secondary : Color.primary)
    }
  }
}
