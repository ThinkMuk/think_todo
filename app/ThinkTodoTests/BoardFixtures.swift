import Foundation
import ThinkTodoCore

@testable import ThinkTodo

/// 주간 보드 계산 테스트가 함께 쓰는 입력 만들기. `DaySnapshot`은 코어 밖에서 직접 만들 수 없어 `make`를 거친다.
enum BoardFixtures {
  static let stamp = Date(timeIntervalSince1970: 1_790_000_000)

  static func category(_ name: String, sortOrder: Int, color: String = "#F2C94C") -> TodoCategory {
    TodoCategory(id: UUID(), name: name, color: color, sortOrder: sortOrder, createdAt: stamp, updatedAt: stamp)
  }

  static func todo(
    _ title: String, on date: CalendarDate, categoryId: UUID?, isDone: Bool = false
  ) -> Todo {
    Todo(
      id: UUID(), date: date, title: title, memo: nil, categoryId: categoryId, isDone: isDone,
      doneAt: isDone ? stamp : nil, sortOrder: 0, routineId: nil, createdAt: stamp, updatedAt: stamp)
  }

  /// 매일 반복하는 루틴. 후보로 따지는 규칙은 코어 테스트가 맡고, 여기서는 카테고리만 달리 둔다.
  static func routine(_ title: String, on date: CalendarDate, categoryId: UUID?) -> Routine {
    Routine(
      id: UUID(), title: title, memo: nil, categoryId: categoryId, weekdays: [1, 2, 3, 4, 5, 6, 7],
      startDate: date, sortOrder: 0, isActive: true, createdAt: stamp, updatedAt: stamp)
  }

  static func snapshot(on date: CalendarDate, categories: [TodoCategory], todos: [Todo]) -> DaySnapshot {
    DaySnapshot.make(date: date, categories: categories, todos: todos, routines: [], skips: [])
  }
}
