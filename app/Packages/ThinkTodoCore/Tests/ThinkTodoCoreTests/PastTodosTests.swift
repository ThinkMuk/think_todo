import Foundation
import Testing

@testable import ThinkTodoCore

private let stamp = Date(timeIntervalSince1970: 100)
private let ref = CalendarDate(year: 2026, month: 12, day: 1)

private func uuid(_ n: Int) -> UUID {
  UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", n))!
}

// Foundation(ObjectiveC)에도 `Category`가 있어 타입 위치에서는 모듈 이름을 붙인다.
private func category(_ n: Int, sortOrder: Int, deletedAt: Date? = nil) -> ThinkTodoCore.Category {
  ThinkTodoCore.Category(
    id: uuid(n), name: "c\(n)", color: "#F2C94C", sortOrder: sortOrder,
    createdAt: stamp, updatedAt: stamp, deletedAt: deletedAt)
}

private func todo(
  _ n: Int, title: String? = nil, date: CalendarDate, categoryId: UUID? = nil, isDone: Bool = false,
  sortOrder: Int = 0, deletedAt: Date? = nil
) -> Todo {
  Todo(
    id: uuid(1000 + n), date: date, title: title ?? "t\(n)", memo: nil, categoryId: categoryId,
    isDone: isDone, doneAt: isDone ? stamp : nil, sortOrder: sortOrder, routineId: nil,
    createdAt: stamp, updatedAt: stamp, deletedAt: deletedAt)
}

private func make(categories: [ThinkTodoCore.Category] = [], todos: [Todo]) -> [PastTodo] {
  PastTodos.make(reference: ref, days: 14, categories: categories, todos: todos)
}

@Suite struct PastTodosTests {
  @Test func windowIsFourteenDays() {
    #expect(PastTodos.windowDays == 14)
  }

  @Test func includesBothEndsOfTheWindow() {
    let todos = [
      todo(1, date: ref.adding(days: -15)),
      todo(2, date: ref.adding(days: -14)),
      todo(3, date: ref.adding(days: -1)),
      todo(4, date: ref),
      todo(5, date: ref.adding(days: 1)),
    ]
    #expect(make(todos: todos).map(\.todo.date) == [ref.adding(days: -1), ref.adding(days: -14)])
  }

  @Test func keepsDoneTodos() {
    let result = make(todos: [todo(1, date: ref.adding(days: -2), isDone: true)])
    #expect(result.count == 1)
    #expect(result[0].todo.isDone == true)
  }

  @Test func dropsDeletedTodos() {
    let result = make(todos: [
      todo(1, date: ref.adding(days: -1), deletedAt: stamp),
      todo(2, date: ref.adding(days: -1)),
    ])
    #expect(result.map(\.todo.title) == ["t2"])
  }

  @Test func treatsDeletedOrUnknownCategoryAsUncategorized() {
    let categories = [category(1, sortOrder: 0, deletedAt: stamp), category(2, sortOrder: 1)]
    let result = make(
      categories: categories,
      todos: [
        todo(1, date: ref.adding(days: -1), categoryId: uuid(1)),  // 삭제된 카테고리
        todo(2, date: ref.adding(days: -1), categoryId: uuid(99)),  // 목록에 없는 카테고리
        todo(3, date: ref.adding(days: -1), categoryId: uuid(2)),
      ])
    let byTitle = Dictionary(uniqueKeysWithValues: result.map { ($0.todo.title, $0.category?.id) })
    #expect(byTitle["t1"] == .some(nil))
    #expect(byTitle["t2"] == .some(nil))
    #expect(byTitle["t3"] == .some(uuid(2)))
  }

  @Test func ordersByDateDescThenCategoryThenTodo() {
    let a = category(1, sortOrder: 0)
    let b = category(2, sortOrder: 1)
    let yesterday = ref.adding(days: -1)
    let todos = [
      todo(1, title: "ref-3", date: ref.adding(days: -3)),
      todo(2, title: "미분류", date: yesterday, categoryId: nil),
      todo(3, title: "B", date: yesterday, categoryId: b.id),
      todo(4, title: "A1", date: yesterday, categoryId: a.id, sortOrder: 1),
      todo(5, title: "A0", date: yesterday, categoryId: a.id, sortOrder: 0),
    ]
    #expect(make(categories: [b, a], todos: todos).map(\.todo.title) == ["A0", "A1", "B", "미분류", "ref-3"])
  }

  @Test func identifiesByTodoID() {
    let result = make(todos: [todo(7, date: ref.adding(days: -1))])
    #expect(result.map(\.id) == [uuid(1007)])
  }
}
