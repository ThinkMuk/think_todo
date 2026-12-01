import Foundation

/// 지난 날짜의 할 일 하나와 그 카테고리. 오늘 화면의 "밀린 일" 행이 카테고리 이름·색을 그릴 수 있게 함께 넘긴다.
public struct PastTodo: Equatable, Sendable, Identifiable {
  public let todo: Todo
  /// 삭제됐거나 모르는 카테고리면 nil(미분류).
  public let category: Category?

  public var id: UUID { todo.id }
}

public enum PastTodos {
  /// 밀린 일을 보는 범위(일). 이 값은 여기 한 곳에만 둔다.
  public static let windowDays = 14

  /// 날짜가 [reference-days, reference-1]이고 삭제 표시가 없는 할 일. 끝낸 것도 포함한다
  /// (체크 직후 다시 읽어도 행과 상세가 남아야 한다. 끝낸 것을 거르는 일은 화면 쪽이 한다).
  /// 순서: 날짜 내림차순 → 카테고리 순서(미분류 맨 뒤) → 할 일 순서. 카테고리·할 일 순서는 `DaySnapshot.make`와 같은 규칙이다.
  public static func make(
    reference: CalendarDate, days: Int, categories: [Category], todos: [Todo]
  ) -> [PastTodo] {
    let first = reference.adding(days: -days)
    let last = reference.adding(days: -1)
    let live = DaySnapshot.liveCategories(categories)

    let inWindow = todos.filter { $0.deletedAt == nil && $0.date >= first && $0.date <= last }
    return Dictionary(grouping: inWindow, by: \.date)
      .sorted { $0.key > $1.key }
      .flatMap { _, dayTodos in
        DaySnapshot.grouped(dayTodos, by: live).flatMap { group in
          group.todos.map { PastTodo(todo: $0, category: group.category) }
        }
      }
  }
}
