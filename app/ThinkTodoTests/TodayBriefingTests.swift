import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct TodayBriefingTests {
  private let today = CalendarDate(year: 2026, month: 12, day: 1)  // 화요일
  private let stamp = Date(timeIntervalSince1970: 1_790_000_000)

  private func uuid(_ n: Int) -> UUID {
    UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", n))!
  }

  private func makeTodo(
    _ n: Int, daysAgo: Int = 0, isDone: Bool = false, categoryId: UUID? = nil, sortOrder: Int = 0
  ) -> Todo {
    Todo(
      id: uuid(n), date: today.adding(days: -daysAgo), title: "t\(n)", memo: nil, categoryId: categoryId,
      isDone: isDone, doneAt: isDone ? stamp : nil, sortOrder: sortOrder, routineId: nil,
      createdAt: stamp, updatedAt: stamp)
  }

  private func makeCategory(_ n: Int, sortOrder: Int) -> TodoCategory {
    TodoCategory(
      id: uuid(900 + n), name: "c\(n)", color: "#F2C94C", sortOrder: sortOrder, createdAt: stamp, updatedAt: stamp)
  }

  /// 매일 반복하는 루틴. 오늘이 시작일이라 오늘 후보가 된다.
  private func makeRoutine(_ n: Int) -> Routine {
    Routine(
      id: uuid(500 + n), title: "r\(n)", memo: nil, categoryId: nil, weekdays: Array(1...7),
      startDate: today, sortOrder: n, isActive: true, createdAt: stamp, updatedAt: stamp)
  }

  private func makeSnapshot(
    todos: [Todo] = [], routines: [Routine] = [], categories: [TodoCategory] = []
  ) -> DaySnapshot {
    DaySnapshot.make(date: today, categories: categories, todos: todos, routines: routines, skips: [])
  }

  /// `PastTodo`는 코어 밖에서 직접 만들 수 없어 코어의 조회 규칙으로 만든다.
  private func makePast(_ todos: [Todo], categories: [TodoCategory] = []) -> [PastTodo] {
    PastTodos.make(reference: today, days: PastTodos.windowDays, categories: categories, todos: todos)
  }

  // MARK: 문장

  @Test(arguments: [
    (3, 5, 2, 0, "오늘 3개 남았고, 밀린 일이 2개 있어요."),
    (3, 5, 0, 1, "오늘 3개 남았어요."),
    (0, 4, 2, 0, "오늘 할 일은 다 끝냈어요. 밀린 일이 2개 있어요."),
    (0, 4, 0, 0, "오늘 할 일을 다 끝냈어요."),
    (0, 0, 2, 1, "오늘 잡힌 일은 없고, 밀린 일이 2개 있어요."),
    (0, 0, 0, 2, "오늘 잡힌 일은 없어요. 루틴 후보가 2개 있어요."),
    (0, 0, 0, 0, "오늘 잡힌 일이 없어요. +로 추가해 보세요."),
  ])
  func messages(remaining: Int, total: Int, overdue: Int, candidates: Int, expected: String) {
    #expect(
      TodayBriefing.message(remaining: remaining, total: total, overdue: overdue, candidates: candidates)
        == expected)
  }

  @Test func briefingMessageUsesItsOwnCounts() {
    let briefing = TodayBriefing.make(
      snapshot: makeSnapshot(todos: [makeTodo(1), makeTodo(2), makeTodo(3, isDone: true)]),
      past: makePast([makeTodo(4, daysAgo: 1)]), kept: [])
    #expect(briefing.message == "오늘 2개 남았고, 밀린 일이 1개 있어요.")
  }

  // MARK: 섹션

  @Test func splitsIntoThreeSections() {
    let snapshot = makeSnapshot(
      todos: [makeTodo(1), makeTodo(2), makeTodo(3, isDone: true)], routines: [makeRoutine(1)])
    let past = makePast([makeTodo(4, daysAgo: 1), makeTodo(5, daysAgo: 2, isDone: true)])

    let briefing = TodayBriefing.make(snapshot: snapshot, past: past, kept: [])

    #expect(briefing.overdue.count == 1)
    #expect(briefing.remaining.count == 2)
    #expect(briefing.done.count == 1)
    #expect(briefing.candidates.count == 1)
    #expect(briefing.overdueCount == 1)
    #expect(briefing.remainingCount == 2)  // 후보는 세지 않는다
    #expect(briefing.doneCount == 1)
    #expect(briefing.totalCount == 3)
    #expect(briefing.overdue[0].isPast == true)
    #expect(briefing.remaining.allSatisfy { !$0.isPast })
    #expect(briefing.done.allSatisfy { !$0.isPast })
  }

  @Test func rowsFollowPastOrderAndSnapshotGroupOrder() {
    let first = makeCategory(1, sortOrder: 0)
    let second = makeCategory(2, sortOrder: 1)
    let todos = [
      makeTodo(1, categoryId: second.id), makeTodo(2, categoryId: nil), makeTodo(3, categoryId: first.id),
    ]
    let pastTodos = [makeTodo(4, daysAgo: 3), makeTodo(5, daysAgo: 1, categoryId: first.id)]
    let categories = [second, first]

    let briefing = TodayBriefing.make(
      snapshot: makeSnapshot(todos: todos, categories: categories),
      past: makePast(pastTodos, categories: categories), kept: [])

    // 지난 할 일: 최근 날짜가 위(past 순서 그대로). 오늘 할 일: 스냅샷 그룹 순서(카테고리 순서, 미분류 맨 뒤).
    #expect(briefing.overdue.map(\.id) == [uuid(5), uuid(4)])
    #expect(briefing.overdue.map { $0.category?.id } == [first.id, nil])
    #expect(briefing.remaining.map(\.id) == [uuid(3), uuid(1), uuid(2)])
    #expect(briefing.remaining.map { $0.category?.id } == [first.id, second.id, nil])
  }

  @Test func keepsJustCheckedRowsInPlaceButCountsThemAsDone() {
    // 오늘 할 일 A를 방금 체크했다.
    let checkedToday = TodayBriefing.make(
      snapshot: makeSnapshot(todos: [makeTodo(1, isDone: true)]), past: [], kept: [uuid(1)])
    #expect(checkedToday.remaining.map(\.id) == [uuid(1)])
    #expect(checkedToday.done.isEmpty)
    #expect(checkedToday.remainingCount == 0)
    #expect(checkedToday.doneCount == 1)

    // 지난 할 일 P를 방금 체크했다. 오늘 숫자는 그대로다.
    let snapshot = makeSnapshot(todos: [makeTodo(2)])
    let checkedPast = TodayBriefing.make(
      snapshot: snapshot, past: makePast([makeTodo(3, daysAgo: 1, isDone: true)]), kept: [uuid(3)])
    #expect(checkedPast.overdue.map(\.id) == [uuid(3)])
    #expect(checkedPast.overdueCount == 0)
    #expect(checkedPast.doneCount == snapshot.doneCount)
    #expect(checkedPast.remainingCount == 1)

    // 자리를 정리하면(kept가 비면) 끝낸 지난 할 일은 목록에서 빠진다.
    let settled = TodayBriefing.make(
      snapshot: snapshot, past: makePast([makeTodo(3, daysAgo: 1, isDone: true)]), kept: [])
    #expect(settled.overdue.isEmpty)
  }

  @Test func keepsJustUncheckedRowsInDone() {
    let briefing = TodayBriefing.make(
      snapshot: makeSnapshot(todos: [makeTodo(1)]), past: [], kept: [uuid(1)])
    #expect(briefing.done.map(\.id) == [uuid(1)])
    #expect(briefing.remaining.isEmpty)
    #expect(briefing.remainingCount == 1)
    #expect(briefing.doneCount == 0)
  }

  @Test func emptyWhenNothingToDraw() {
    let empty = TodayBriefing.make(snapshot: makeSnapshot(), past: [], kept: [])
    #expect(empty.isEmpty)

    let onlyCandidate = TodayBriefing.make(
      snapshot: makeSnapshot(routines: [makeRoutine(1)]), past: [], kept: [])
    #expect(!onlyCandidate.isEmpty)
    #expect(onlyCandidate.candidates.count == 1)

    let onlyOverdue = TodayBriefing.make(
      snapshot: makeSnapshot(), past: makePast([makeTodo(1, daysAgo: 1)]), kept: [])
    #expect(!onlyOverdue.isEmpty)
  }
}
