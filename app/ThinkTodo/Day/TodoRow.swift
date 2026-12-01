import SwiftUI
import ThinkTodoCore

/// 할 일 한 줄. 왼쪽 원을 누르면 완료를 토글하고, 나머지를 누르면 상세로 간다(상세는 목록이 건다). 메모가 있으면 제목 오른쪽에 작은 표시가 붙는다.
struct TodoRow: View {
  let todo: Todo
  let onToggle: () -> Void

  var body: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      Button(action: onToggle) {
        Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(todo.isDone ? DesignTokens.Palette.done : Color.secondary)
          .imageScale(.large)
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(todo.isDone ? "완료 해제" : "완료")

      Text(todo.title)
        .strikethrough(todo.isDone)
        .foregroundStyle(todo.isDone ? Color.secondary : Color.primary)

      if hasMemo {
        Image(systemName: "note.text")
          .font(.caption)
          .foregroundStyle(.secondary)
          .accessibilityLabel("메모 있음")
      }
    }
  }

  /// 공백뿐인 메모는 메모 없음으로 본다(`DayViewModel`이 저장할 때와 같은 기준).
  private var hasMemo: Bool {
    todo.memo?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
  }
}
