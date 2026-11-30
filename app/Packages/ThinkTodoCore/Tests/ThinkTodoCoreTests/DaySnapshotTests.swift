import Foundation
import Testing

@testable import ThinkTodoCore

private let stamp = Date(timeIntervalSince1970: 100)
private let today = CalendarDate(year: 2026, month: 12, day: 1)  // 화요일

private func uuid(_ n: Int) -> UUID {
  UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", n))!
}

// Foundation(ObjectiveC)에도 `Category`가 있어 타입 위치에서는 모듈 이름을 붙인다.
private func category(
  _ n: Int, sortOrder: Int, createdAt: Date = stamp, deletedAt: Date? = nil
) -> ThinkTodoCore.Category {
  ThinkTodoCore.Category(
    id: uuid(n), name: "c\(n)", color: "#F2C94C", sortOrder: sortOrder,
    createdAt: createdAt, updatedAt: stamp, deletedAt: deletedAt)
}

private func todo(
  _ n: Int, date: CalendarDate = today, categoryId: UUID? = nil, isDone: Bool = false,
  sortOrder: Int = 0, createdAt: Date = stamp, deletedAt: Date? = nil
) -> Todo {
  Todo(
    id: uuid(1000 + n), date: date, title: "t\(n)", memo: nil, categoryId: categoryId,
    isDone: isDone, doneAt: isDone ? stamp : nil, sortOrder: sortOrder, routineId: nil,
    createdAt: createdAt, updatedAt: stamp, deletedAt: deletedAt)
}

private func routine(_ n: Int = 1, startDate: CalendarDate = today) -> Routine {
  Routine(
    id: uuid(2000 + n), title: "r\(n)", memo: nil, categoryId: nil, weekdays: Array(1...7),
    startDate: startDate, sortOrder: n, isActive: true, createdAt: stamp, updatedAt: stamp)
}

private func make(
  categories: [ThinkTodoCore.Category] = [], todos: [Todo] = [], routines: [Routine] = [], skips: [RoutineSkip] = []
) -> DaySnapshot {
  DaySnapshot.make(date: today, categories: categories, todos: todos, routines: routines, skips: skips)
}

private func titles(_ group: DaySnapshot.Group) -> [String] { group.todos.map(\.title) }

@Suite struct DaySnapshotTests {
  @Test func groupsByCategoryInSortOrder() {
    let categories = [category(1, sortOrder: 2), category(2, sortOrder: 0), category(3, sortOrder: 1)]
    let todos = [
      todo(1, categoryId: uuid(1)), todo(2, categoryId: uuid(2)), todo(3, categoryId: uuid(3)),
      todo(4, categoryId: nil),
    ]
    let snapshot = make(categories: categories, todos: todos)
    #expect(snapshot.date == today)
    // sortOrder 순(2, 3, 1), 미분류는 맨 뒤
    #expect(snapshot.groups.map { $0.category?.id } == [uuid(2), uuid(3), uuid(1), nil])
    #expect(snapshot.groups.map(titles) == [["t2"], ["t3"], ["t1"], ["t4"]])
  }

  @Test func uncategorizedGroupIsLastEvenWhenCategoriesSortHigh() {
    let snapshot = make(
      categories: [category(1, sortOrder: 999)], todos: [todo(1, categoryId: nil), todo(2, categoryId: uuid(1))])
    #expect(snapshot.groups.map { $0.category?.id } == [uuid(1), nil])
  }

  @Test func todoOfDeletedCategoryGoesToUncategorized() {
    let categories = [category(1, sortOrder: 0, deletedAt: stamp), category(2, sortOrder: 1)]
    let todos = [
      todo(1, categoryId: uuid(1), sortOrder: 2),  // 삭제된 카테고리
      todo(2, categoryId: nil, sortOrder: 1),
      todo(3, categoryId: uuid(2)),
    ]
    let snapshot = make(categories: categories, todos: todos)
    #expect(snapshot.groups.map { $0.category?.id } == [uuid(2), nil])
    // 삭제된 카테고리의 할 일은 처음부터 미분류였던 할 일과 한 그룹으로 sortOrder 순
    #expect(titles(snapshot.groups[1]) == ["t2", "t1"])
  }

  @Test func todoOfUnknownCategoryGoesToUncategorized() {
    // 서버는 외래 키를 걸지 않아 카테고리가 아직 안 올라온 채로 할 일이 먼저 올 수 있다.
    let snapshot = make(categories: [], todos: [todo(1, categoryId: uuid(77))])
    #expect(snapshot.groups.map { $0.category?.id } == [nil])
    #expect(snapshot.totalCount == 1)
  }

  @Test func deletedTodosExcluded() {
    let todos = [todo(1), todo(2, isDone: true, deletedAt: stamp), todo(3)]
    let snapshot = make(todos: todos)
    #expect(snapshot.groups.flatMap(\.todos).map(\.title) == ["t1", "t3"])
    #expect(snapshot.totalCount == 2)
    #expect(snapshot.doneCount == 0)
  }

  @Test func onlyTodosOfTheGivenDate() {
    let tomorrow = today.adding(days: 1)
    let snapshot = make(todos: [todo(1), todo(2, date: tomorrow), todo(3, date: today.adding(days: -1))])
    #expect(snapshot.groups.flatMap(\.todos).map(\.title) == ["t1"])
    #expect(snapshot.totalCount == 1)
  }

  @Test func emptyCategoriesProduceNoGroup() {
    let snapshot = make(categories: [category(1, sortOrder: 0), category(2, sortOrder: 1)], todos: [todo(1, categoryId: uuid(2))])
    #expect(snapshot.groups.map { $0.category?.id } == [uuid(2)])
    #expect(make().groups.isEmpty)
  }

  @Test func countsExcludeCandidates() {
    // 후보 2개(결정 안 함)는 개수에 들어가지 않는다.
    let todos = [todo(1, isDone: true), todo(2), todo(3, isDone: true)]
    let snapshot = make(todos: todos, routines: [routine(1), routine(2)])
    #expect(snapshot.candidates.count == 2)
    #expect(snapshot.totalCount == 3)
    #expect(snapshot.doneCount == 2)
    // 할 일이 없고 후보만 있으면 0/0
    let onlyCandidates = make(routines: [routine(1)])
    #expect(onlyCandidates.candidates.count == 1)
    #expect(onlyCandidates.totalCount == 0)
    #expect(onlyCandidates.doneCount == 0)
  }

  @Test func countsIncludeDoneAndUndoneAcrossGroups() {
    let categories = [category(1, sortOrder: 0)]
    let todos = [todo(1, categoryId: uuid(1), isDone: true), todo(2, categoryId: uuid(1)), todo(3, isDone: true)]
    let snapshot = make(categories: categories, todos: todos)
    #expect(snapshot.totalCount == 3)
    #expect(snapshot.doneCount == 2)
  }

  @Test func todosWithinGroupSortedBySortOrder() {
    let early = Date(timeIntervalSince1970: 10)
    let late = Date(timeIntervalSince1970: 20)
    let todos = [
      todo(1, sortOrder: 5),
      todo(2, sortOrder: 1, createdAt: late),
      todo(3, sortOrder: 1, createdAt: early),
      todo(4, sortOrder: 3),
    ]
    let snapshot = make(todos: todos)
    // sortOrder가 같으면 createdAt, 그래도 같으면 id 순이라 기기마다 같은 순서가 나온다.
    #expect(snapshot.groups.map(titles) == [["t3", "t2", "t4", "t1"]])
  }

  @Test func categoriesWithSameSortOrderAreOrderedByCreatedAtThenID() {
    let early = Date(timeIntervalSince1970: 10)
    let first = category(2, sortOrder: 0, createdAt: early)
    let second = category(1, sortOrder: 0)
    let third = category(3, sortOrder: 0)  // second와 createdAt이 같아 id 순
    let snapshot = make(
      categories: [third, second, first],
      todos: [todo(1, categoryId: uuid(1)), todo(2, categoryId: uuid(2)), todo(3, categoryId: uuid(3))])
    #expect(snapshot.groups.map { $0.category?.id } == [uuid(2), uuid(1), uuid(3)])
  }

  @Test func candidatesFollowRoutineDecisions() {
    let accepted = routine(1)
    let skipped = routine(2)
    let pending = routine(3)
    let acceptedTodo = Todo(
      id: DeterministicID.routineTodo(routineId: accepted.id, date: today), date: today, title: "r1", memo: nil,
      categoryId: nil, isDone: false, doneAt: nil, sortOrder: 0, routineId: accepted.id,
      createdAt: stamp, updatedAt: stamp)
    let skip = RoutineSkip(
      id: DeterministicID.routineSkip(routineId: skipped.id, date: today), routineId: skipped.id, date: today,
      createdAt: stamp, updatedAt: stamp)
    let snapshot = make(todos: [acceptedTodo], routines: [accepted, skipped, pending], skips: [skip])
    #expect(snapshot.candidates.map(\.id) == [pending.id])
    // 수락된 루틴은 일반 할 일처럼 그룹에 들어가 개수에 센다.
    #expect(snapshot.groups.flatMap(\.todos).map(\.title) == ["r1"])
    #expect(snapshot.totalCount == 1)
  }

  @Test func deletedAndPostponedRoutineTodosStillCountAsDecided() {
    // 삭제 표시된 루틴 할 일, 다른 날짜로 미뤄진 루틴 할 일은 화면 목록에는 안 나오지만 후보로도 돌아오지 않는다.
    let target = routine(1)
    let deleted = Todo(
      id: DeterministicID.routineTodo(routineId: target.id, date: today), date: today, title: "r1", memo: nil,
      categoryId: nil, isDone: false, doneAt: nil, sortOrder: 0, routineId: target.id,
      createdAt: stamp, updatedAt: stamp, deletedAt: stamp)
    let deletedSnapshot = make(todos: [deleted], routines: [target])
    #expect(deletedSnapshot.candidates.isEmpty)
    #expect(deletedSnapshot.groups.isEmpty)

    var postponed = deleted
    postponed.deletedAt = nil
    postponed.date = today.adding(days: 3)
    let postponedSnapshot = make(todos: [postponed], routines: [target])
    #expect(postponedSnapshot.candidates.isEmpty)
    #expect(postponedSnapshot.groups.isEmpty)
    #expect(postponedSnapshot.totalCount == 0)
  }
}
