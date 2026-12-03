import Foundation
import Testing
import os

@testable import ThinkTodoCore

// 밀리초 단위로 어긋나지 않는 시각. `ContractCoding.truncatedToMillis`가 내는 값과 같은 식으로 만든다.
private func at(_ millis: Int) -> Date {
  Date(timeIntervalSince1970: Double(1_800_000_000_000 + millis) / 1000)
}

private let day = CalendarDate(year: 2026, month: 12, day: 1)  // 화요일
private let nextDay = CalendarDate(year: 2026, month: 12, day: 2)

private func uuid(_ n: Int) -> UUID {
  UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", n))!
}

/// 테스트가 직접 움직이는 시계.
private final class TestClock: Sendable {
  private let state: OSAllocatedUnfairLock<Date>
  init(_ date: Date) { state = OSAllocatedUnfairLock(initialState: date) }
  var now: Date { state.withLock { $0 } }
  func set(_ date: Date) { state.withLock { $0 = date } }
}

private struct Fixture {
  let clock: TestClock
  let store: InMemoryStore
  let service: TodoService

  init(start: Date = at(0)) {
    let clock = TestClock(start)
    let store = InMemoryStore()
    self.clock = clock
    self.store = store
    self.service = TodoService(store: store, now: { clock.now })
  }

  func todo(_ id: UUID) async throws -> Todo? { await store.fetchAll().todos.first { $0.id == id } }
  func category(_ id: UUID) async throws -> ThinkTodoCore.Category? {
    await store.fetchAll().categories.first { $0.id == id }
  }
  func routine(_ id: UUID) async throws -> Routine? { await store.fetchAll().routines.first { $0.id == id } }
}

private func newCategory(_ n: Int = 1, name: String = "공부", color: String = "#F2C94C") -> ThinkTodoCore.Category {
  ThinkTodoCore.Category(
    id: uuid(n), name: name, color: color, sortOrder: n, createdAt: at(0), updatedAt: at(0))
}

private func newRoutine(
  _ n: Int = 1, title: String = "운동", categoryId: UUID? = nil, weekdays: [Int] = Array(1...7),
  startDate: CalendarDate = day
) -> Routine {
  Routine(
    id: uuid(200 + n), title: title, memo: "30분", categoryId: categoryId, weekdays: weekdays,
    startDate: startDate, sortOrder: n, isActive: true, createdAt: at(0), updatedAt: at(0))
}

@Suite struct LocalClockTests {
  @Test func usesNowWhenAheadOfPrevious() {
    #expect(LocalClock.bumped(now: at(100), after: at(10)) == at(100))
    #expect(LocalClock.bumped(now: at(100), after: nil) == at(100))
  }

  @Test func addsOneMillisecondWhenNowIsNotAhead() {
    #expect(LocalClock.bumped(now: at(10), after: at(10)) == at(11))
    #expect(LocalClock.bumped(now: at(0), after: at(10)) == at(11))
    #expect(LocalClock.bumped(now: at(11), after: at(10)) == at(11))
  }

  @Test func truncatesToMilliseconds() {
    let withMicros = Date(timeIntervalSince1970: at(100).timeIntervalSince1970 + 0.000_437)
    #expect(LocalClock.bumped(now: withMicros, after: nil) == at(100))
    #expect(LocalClock.bumped(now: withMicros, after: withMicros) == at(101))
  }

  @Test func isExactAtStringLevel() {
    // 밀리초 문자열로 봐도 정확히 1ms씩 커진다(Double 오차로 한 칸 건너뛰거나 못 올라가면 안 된다).
    var current = Date(timeIntervalSince1970: 1_780_000_000.123)
    for _ in 0..<2_000 {
      let next = LocalClock.bumped(now: current, after: current)
      let before = ContractCoding.formatInstant(current)!
      let after = ContractCoding.formatInstant(next)!
      let millisOf = { (s: String) -> Int in Int(s.suffix(4).prefix(3))! }
      #expect((millisOf(after) - millisOf(before) + 1000) % 1000 == 1, "\(before) -> \(after)")
      current = next
    }
  }
}

@Suite struct TodoServiceTests {
  // MARK: - 추가

  @Test func addTodoTrimsTitleAndRejectsEmpty() async throws {
    let f = Fixture()
    let todo = try await f.service.addTodo(title: "  장보기 \n", date: day, categoryId: nil)
    #expect(todo.title == "장보기")
    #expect(todo.date == day)
    #expect(todo.isDone == false)
    #expect(todo.doneAt == nil)
    #expect(todo.deletedAt == nil)
    #expect(todo.createdAt == at(0))
    #expect(todo.updatedAt == at(0))

    await #expect(throws: TodoServiceError.invalidTitle) {
      try await f.service.addTodo(title: "", date: day, categoryId: nil)
    }
    await #expect(throws: TodoServiceError.invalidTitle) {
      try await f.service.addTodo(title: " \t\n ", date: day, categoryId: nil)
    }
    // 저장된 것은 처음 하나뿐이다.
    #expect(await f.store.fetchAll().todos == [todo])
  }

  @Test func addTodoRejectsTitleLongerThan200() async throws {
    let f = Fixture()
    _ = try await f.service.addTodo(title: String(repeating: "a", count: 200), date: day, categoryId: nil)
    await #expect(throws: TodoServiceError.invalidTitle) {
      try await f.service.addTodo(title: String(repeating: "a", count: 201), date: day, categoryId: nil)
    }
    // 길이는 UTF-16 단위로 센다(서버가 어떤 단위로 세어도 넘지 않도록 가장 엄격한 쪽). 이모지 하나는 2 단위다.
    _ = try await f.service.addTodo(title: String(repeating: "😀", count: 100), date: day, categoryId: nil)
    await #expect(throws: TodoServiceError.invalidTitle) {
      try await f.service.addTodo(title: String(repeating: "😀", count: 101), date: day, categoryId: nil)
    }
    #expect(await f.store.fetchAll().todos.count == 2)
  }

  @Test func addTodoSortOrderIsMaxPlusOneWithinDateAndCategory() async throws {
    let f = Fixture()
    let category = uuid(1)
    let a = try await f.service.addTodo(title: "a", date: day, categoryId: category)
    let b = try await f.service.addTodo(title: "b", date: day, categoryId: category)
    let c = try await f.service.addTodo(title: "c", date: day, categoryId: category)
    #expect([a, b, c].map(\.sortOrder) == [0, 1, 2])

    // 다른 카테고리, 카테고리 없음, 다른 날짜는 각자 처음부터 센다.
    let otherCategory = try await f.service.addTodo(title: "x", date: day, categoryId: uuid(2))
    let none = try await f.service.addTodo(title: "y", date: day, categoryId: nil)
    let otherDay = try await f.service.addTodo(title: "z", date: nextDay, categoryId: category)
    #expect([otherCategory, none, otherDay].map(\.sortOrder) == [0, 0, 0])

    // 가장 큰 값 + 1이다. 중간이 비어도, 순서가 바뀌어도 마찬가지다.
    var moved = b
    moved.sortOrder = 10
    try await f.service.update(moved)
    #expect(try await f.service.addTodo(title: "d", date: day, categoryId: category).sortOrder == 11)
  }

  @Test func addedTodosAreIndependentOfDeletedOnesForSortOrder() async throws {
    let f = Fixture()
    let a = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    let b = try await f.service.addTodo(title: "b", date: day, categoryId: nil)
    try await f.service.delete(todo: b.id)
    // 삭제된 것은 화면에 없으므로 살아 있는 것 중 가장 큰 값 + 1이다.
    #expect(try await f.service.addTodo(title: "c", date: day, categoryId: nil).sortOrder == a.sortOrder + 1)
  }

  // MARK: - 수정·완료·삭제

  @Test func updateKeepsIdentityAndAppliesFields() async throws {
    let f = Fixture()
    let original = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(500))

    var edited = original
    edited.title = "  b  "
    edited.memo = "메모"
    edited.categoryId = uuid(7)
    edited.date = nextDay
    try await f.service.update(edited)

    let stored = try #require(try await f.todo(original.id))
    #expect(stored.id == original.id)
    #expect(stored.createdAt == original.createdAt)
    #expect(stored.title == "b")
    #expect(stored.memo == "메모")
    #expect(stored.categoryId == uuid(7))
    #expect(stored.date == nextDay)
    #expect(stored.updatedAt == at(500))
    #expect(stored.deletedAt == nil)
  }

  @Test func updateRejectsInvalidInputAndLeavesStoreUntouched() async throws {
    let f = Fixture()
    let original = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(500))

    var emptyTitle = original
    emptyTitle.title = "  "
    await #expect(throws: TodoServiceError.invalidTitle) { try await f.service.update(emptyTitle) }

    var tooLong = original
    tooLong.title = String(repeating: "a", count: 201)
    await #expect(throws: TodoServiceError.invalidTitle) { try await f.service.update(tooLong) }

    var doneWithoutDoneAt = original
    doneWithoutDoneAt.isDone = true
    await #expect(throws: TodoServiceError.inconsistentDoneState) { try await f.service.update(doneWithoutDoneAt) }

    var doneAtWithoutDone = original
    doneAtWithoutDone.doneAt = at(1)
    await #expect(throws: TodoServiceError.inconsistentDoneState) { try await f.service.update(doneAtWithoutDone) }

    var deleting = original
    deleting.deletedAt = at(500)
    await #expect(throws: TodoServiceError.cannotSetDeletedAt) { try await f.service.update(deleting) }

    await #expect(throws: TodoServiceError.notFound) { try await f.service.update(todoNamed(uuid(99))) }

    #expect(try await f.todo(original.id) == original)
  }

  @Test func updateAcceptsConsistentDoneState() async throws {
    let f = Fixture()
    var todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(10))
    todo.isDone = true
    todo.doneAt = at(10)
    try await f.service.update(todo)
    #expect(try await f.todo(todo.id)?.isDone == true)
    #expect(try await f.todo(todo.id)?.doneAt == at(10))
  }

  // MARK: - 바꾼 필드만 반영하는 수정 (`update(from:to:)`)

  @Test func fieldUpdateAppliesOnlyChangedFieldsToTheFreshRecord() async throws {
    let f = Fixture()
    let opened = try await f.service.addTodo(title: "a", date: day, categoryId: nil)

    // 상세 화면을 연 뒤 다른 기기의 변경이 동기화로 들어왔다: 완료, 다른 날짜, 다른 카테고리.
    f.clock.set(at(100))
    try await f.service.toggleDone(opened.id)
    try await f.service.postpone(opened.id, to: nextDay)

    f.clock.set(at(500))
    var edited = opened
    edited.memo = "메모"
    let wrote = try await f.service.update(from: opened, to: edited)

    #expect(wrote)
    let stored = try #require(try await f.todo(opened.id))
    #expect(stored.memo == "메모")
    #expect(stored.title == "a")
    #expect(stored.isDone, "열 때의 사본(미완료)으로 덮어쓰지 않는다")
    #expect(stored.doneAt == at(100))
    #expect(stored.date == nextDay)
    #expect(stored.createdAt == opened.createdAt)
    #expect(stored.updatedAt == at(500))
  }

  @Test func fieldUpdateKeepsAnotherDevicesEditsToFieldsTheUserDidNotTouch() async throws {
    let f = Fixture()
    let opened = try await f.service.addTodo(title: "a", date: day, categoryId: nil)

    // 상세 화면을 연 뒤 다른 기기가 제목과 카테고리를 바꿨다(편집 화면에서 고르는 바로 그 필드들).
    f.clock.set(at(100))
    var otherDevice = opened
    otherDevice.title = "다른 기기"
    otherDevice.categoryId = uuid(7)
    try await f.service.update(otherDevice)

    f.clock.set(at(500))
    var edited = opened
    edited.memo = "메모"
    #expect(try await f.service.update(from: opened, to: edited))

    let stored = try #require(try await f.todo(opened.id))
    #expect(stored.memo == "메모")
    #expect(stored.title == "다른 기기", "손대지 않은 제목은 열 때의 값으로 되돌리지 않는다")
    #expect(stored.categoryId == uuid(7), "손대지 않은 카테고리도 마찬가지다")
  }

  @Test func fieldUpdateTrimsTitleAndCanChangeCategory() async throws {
    let f = Fixture()
    let opened = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(500))

    var edited = opened
    edited.title = "  b  "
    edited.categoryId = uuid(7)
    #expect(try await f.service.update(from: opened, to: edited))

    let stored = try #require(try await f.todo(opened.id))
    #expect(stored.title == "b")
    #expect(stored.categoryId == uuid(7))
    #expect(stored.memo == nil)
  }

  @Test func fieldUpdateTreatsWhitespaceOnlyTitleEditAsUnchanged() async throws {
    let f = Fixture()
    let opened = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(100))
    var otherDevice = opened
    otherDevice.title = "다른 기기"
    try await f.service.update(otherDevice)
    let before = try #require(try await f.todo(opened.id))

    f.clock.set(at(500))
    var edited = opened
    edited.title = "a  "
    #expect(try await f.service.update(from: opened, to: edited) == false)
    #expect(try await f.todo(opened.id) == before, "공백만 덧붙인 제목으로 다른 기기의 제목을 덮지 않는다")
  }

  @Test func fieldUpdateWithNothingChangedWritesNothing() async throws {
    let f = Fixture()
    let opened = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(500))

    #expect(try await f.service.update(from: opened, to: opened) == false)
    #expect(try await f.todo(opened.id) == opened, "updatedAt도 그대로다")

    // 다른 필드(완료)만 다르게 들어와도 세 필드가 같으면 쓰지 않는다.
    var toggledOnly = opened
    toggledOnly.isDone = true
    toggledOnly.doneAt = at(1)
    #expect(try await f.service.update(from: opened, to: toggledOnly) == false)
    #expect(try await f.todo(opened.id) == opened)
  }

  @Test func fieldUpdateWritesNothingWhenTheStoredRecordAlreadyHasTheValue() async throws {
    let f = Fixture()
    let opened = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    // 다른 기기가 같은 메모를 먼저 달았다.
    f.clock.set(at(100))
    var other = opened
    other.memo = "메모"
    _ = try await f.service.update(from: opened, to: other)

    f.clock.set(at(500))
    #expect(try await f.service.update(from: opened, to: other) == false)
    #expect(try await f.todo(opened.id)?.updatedAt == at(100), "다시 쓰지 않는다")
  }

  @Test func fieldUpdateOnADeletedOrUnknownTodoThrowsNotFound() async throws {
    let f = Fixture()
    let opened = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(100))
    try await f.service.delete(todo: opened.id)
    let tombstone = try #require(try await f.todo(opened.id))

    var edited = opened
    edited.memo = "메모"
    await #expect(throws: TodoServiceError.notFound) { try await f.service.update(from: opened, to: edited) }
    #expect(try await f.todo(opened.id) == tombstone, "되살리지 않는다")

    var unknown = todoNamed(uuid(99))
    unknown.memo = "x"
    await #expect(throws: TodoServiceError.notFound) {
      try await f.service.update(from: todoNamed(uuid(99)), to: unknown)
    }
  }

  @Test func fieldUpdateValidatesOnlyChangedFieldsAndLeavesStoreUntouched() async throws {
    let f = Fixture()
    let opened = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(500))

    var emptyTitle = opened
    emptyTitle.title = "  "
    await #expect(throws: TodoServiceError.invalidTitle) { try await f.service.update(from: opened, to: emptyTitle) }

    var tooLong = opened
    tooLong.title = String(repeating: "a", count: 201)
    await #expect(throws: TodoServiceError.invalidTitle) { try await f.service.update(from: opened, to: tooLong) }

    var nulMemo = opened
    nulMemo.memo = "a\u{0}b"
    await #expect(throws: TodoServiceError.invalidMemo) { try await f.service.update(from: opened, to: nulMemo) }

    #expect(try await f.todo(opened.id) == opened)

    // 제목을 건드리지 않았으면 제목 검사는 없다(열 때 이미 있던 값이 검사에 걸려도 메모는 저장된다).
    var memoOnly = emptyTitle
    memoOnly.title = opened.title
    memoOnly.memo = "메모"
    #expect(try await f.service.update(from: opened, to: memoOnly))
    #expect(try await f.todo(opened.id)?.memo == "메모")
  }

  @Test func fieldUpdateRaisesUpdatedAtByAtLeastOneMillisecond() async throws {
    let f = Fixture(start: at(1000))
    let opened = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(0))  // 시계가 뒤로 갔다

    var edited = opened
    edited.memo = "메모"
    #expect(try await f.service.update(from: opened, to: edited))
    #expect(try await f.todo(opened.id)?.updatedAt == at(1001))
  }

  @Test func toggleDoneSetsAndClearsDoneAt() async throws {
    let f = Fixture()
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)

    f.clock.set(at(100))
    try await f.service.toggleDone(todo.id)
    let done = try #require(try await f.todo(todo.id))
    #expect(done.isDone)
    #expect(done.doneAt == at(100))
    #expect(done.updatedAt == at(100))

    f.clock.set(at(200))
    try await f.service.toggleDone(todo.id)
    let undone = try #require(try await f.todo(todo.id))
    #expect(!undone.isDone)
    #expect(undone.doneAt == nil)
    #expect(undone.updatedAt == at(200))
  }

  @Test func postponeMovesNotCopies() async throws {
    let f = Fixture()
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    let other = try await f.service.addTodo(title: "b", date: nextDay, categoryId: nil)

    f.clock.set(at(100))
    try await f.service.postpone(todo.id, to: nextDay)

    let originalDay = try await f.service.day(day)
    let newDay = try await f.service.day(nextDay)
    #expect(originalDay.totalCount == 0)
    #expect(newDay.totalCount == 2)
    #expect(newDay.groups.flatMap(\.todos).map(\.id).contains(todo.id))
    #expect(await f.store.fetchAll().todos.count == 2)  // 복사본이 생기지 않았다
    let moved = try #require(try await f.todo(todo.id))
    #expect(moved.date == nextDay)
    #expect(moved.updatedAt == at(100))
    // 도착한 날의 같은 카테고리 맨 뒤에 놓인다.
    #expect(moved.sortOrder == other.sortOrder + 1)
  }

  @Test func postponeToSameDateChangesNothing() async throws {
    let f = Fixture()
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(100))
    try await f.service.postpone(todo.id, to: day)
    #expect(try await f.todo(todo.id) == todo)
  }

  @Test func deleteSetsDeletedAt() async throws {
    let f = Fixture()
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)

    f.clock.set(at(100))
    try await f.service.delete(todo: todo.id)

    let stored = try #require(try await f.todo(todo.id))  // 삭제 표시로 남는다
    #expect(stored.deletedAt == at(100))
    #expect(stored.updatedAt == at(100))
    #expect(try await f.service.day(day).totalCount == 0)
    #expect(await f.store.pending(limit: 10).todos == [stored])
  }

  @Test func deleteTwiceIsNoOpAndUnknownThrows() async throws {
    let f = Fixture()
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    f.clock.set(at(100))
    try await f.service.delete(todo: todo.id)
    let tombstone = try #require(try await f.todo(todo.id))

    f.clock.set(at(900))
    try await f.service.delete(todo: todo.id)
    #expect(try await f.todo(todo.id) == tombstone)  // 두 번째 삭제는 값을 바꾸지 않는다
    await #expect(throws: TodoServiceError.notFound) { try await f.service.delete(todo: uuid(99)) }
  }

  @Test func deletedTodosCannotBeChangedAgain() async throws {
    let f = Fixture()
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    let other = try await f.service.addTodo(title: "b", date: day, categoryId: nil)
    f.clock.set(at(100))
    try await f.service.delete(todo: todo.id)
    let tombstone = try #require(try await f.todo(todo.id))

    f.clock.set(at(200))
    var revived = todo
    revived.title = "revived"
    await #expect(throws: TodoServiceError.notFound) { try await f.service.update(revived) }
    await #expect(throws: TodoServiceError.notFound) { try await f.service.toggleDone(todo.id) }
    await #expect(throws: TodoServiceError.notFound) { try await f.service.postpone(todo.id, to: nextDay) }
    await #expect(throws: TodoServiceError.notFound) { try await f.service.reorder(ids: [other.id, todo.id]) }

    #expect(try await f.todo(todo.id) == tombstone)
    #expect(try await f.todo(other.id) == other)  // reorder가 실패하면 다른 것도 바뀌지 않는다
  }

  // MARK: - 순서

  @Test func reorderAssignsPositionsAndTouchesOnlyChanged() async throws {
    let f = Fixture()
    let a = try await f.service.addTodo(title: "a", date: day, categoryId: nil)  // sortOrder 0
    let b = try await f.service.addTodo(title: "b", date: day, categoryId: nil)  // 1
    let c = try await f.service.addTodo(title: "c", date: day, categoryId: nil)  // 2

    f.clock.set(at(100))
    try await f.service.reorder(ids: [c.id, b.id, a.id])

    let stored = await f.store.fetchAll().todos.sorted { $0.sortOrder < $1.sortOrder }
    #expect(stored.map(\.title) == ["c", "b", "a"])
    #expect(stored.map(\.sortOrder) == [0, 1, 2])
    // b는 자리가 그대로라 건드리지 않는다.
    #expect(try await f.todo(b.id) == b)
    #expect(try await f.todo(a.id)?.updatedAt == at(100))
    #expect(try await f.todo(c.id)?.updatedAt == at(100))
  }

  @Test func reorderRejectsDuplicatesAndUnknownIDs() async throws {
    let f = Fixture()
    let a = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    let b = try await f.service.addTodo(title: "b", date: day, categoryId: nil)
    f.clock.set(at(100))

    await #expect(throws: TodoServiceError.duplicateIDs) { try await f.service.reorder(ids: [a.id, a.id]) }
    await #expect(throws: TodoServiceError.notFound) { try await f.service.reorder(ids: [b.id, uuid(99), a.id]) }
    #expect(try await f.todo(a.id) == a)
    #expect(try await f.todo(b.id) == b)
  }

  // MARK: - updatedAt 불변식 (계약 6장 1번)

  @Test func everyMutationIncludingDeleteAdvancesUpdatedAt() async throws {
    let f = Fixture()  // 시계는 at(0)에 고정이다.
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    let sibling = try await f.service.addTodo(title: "b", date: day, categoryId: nil)
    var seen = todo.updatedAt
    #expect(seen == at(0))

    func advanced(_ expected: Int, _ step: String) async throws {
      let current = try #require(try await f.todo(todo.id)).updatedAt
      #expect(current > seen, "\(step): \(current) > \(seen)")
      #expect(current == at(expected), "\(step)")
      seen = current
    }

    var edited = todo
    edited.title = "edited"
    try await f.service.update(edited)
    try await advanced(1, "update")
    try await f.service.toggleDone(todo.id)
    try await advanced(2, "toggleDone")
    try await f.service.toggleDone(todo.id)
    try await advanced(3, "toggleDone again")
    try await f.service.reorder(ids: [sibling.id, todo.id])  // todo의 자리가 0 -> 1로 바뀐다
    try await advanced(4, "reorder")
    try await f.service.postpone(todo.id, to: nextDay)
    try await advanced(5, "postpone")
    try await f.service.delete(todo: todo.id)
    try await advanced(6, "delete")
    #expect(try await f.todo(todo.id)?.deletedAt == at(6))
  }

  @Test func categoryAndRoutineMutationsAdvanceUpdatedAtToo() async throws {
    let f = Fixture()
    let category = newCategory()
    try await f.service.save(category: category)
    #expect(try await f.category(category.id)?.updatedAt == at(0))
    var renamed = category
    renamed.name = "운동"
    try await f.service.save(category: renamed)
    #expect(try await f.category(category.id)?.updatedAt == at(1))
    try await f.service.delete(category: category.id)
    #expect(try await f.category(category.id)?.updatedAt == at(2))
    #expect(try await f.category(category.id)?.deletedAt == at(2))

    let routine = newRoutine()
    try await f.service.save(routine: routine)
    #expect(try await f.routine(routine.id)?.updatedAt == at(0))
    var edited = routine
    edited.title = "달리기"
    try await f.service.save(routine: edited)
    #expect(try await f.routine(routine.id)?.updatedAt == at(1))
    try await f.service.delete(routine: routine.id)
    #expect(try await f.routine(routine.id)?.updatedAt == at(2))
    #expect(try await f.routine(routine.id)?.deletedAt == at(2))
  }

  @Test func updatedAtFollowsClockWhenAheadAndNeverGoesBack() async throws {
    let f = Fixture(start: at(1_000))
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    #expect(todo.updatedAt == at(1_000))

    f.clock.set(at(5_000))
    try await f.service.toggleDone(todo.id)
    #expect(try await f.todo(todo.id)?.updatedAt == at(5_000))

    f.clock.set(at(0))  // 시계가 뒤로 갔다
    try await f.service.toggleDone(todo.id)
    #expect(try await f.todo(todo.id)?.updatedAt == at(5_001))
    try await f.service.delete(todo: todo.id)
    #expect(try await f.todo(todo.id)?.updatedAt == at(5_002))
  }

  @Test func timestampsAreTruncatedToMilliseconds() async throws {
    let withMicros = Date(timeIntervalSince1970: at(250).timeIntervalSince1970 + 0.000_437)
    let f = Fixture(start: withMicros)
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    #expect(todo.createdAt == at(250))
    #expect(todo.updatedAt == at(250))
    f.clock.set(Date(timeIntervalSince1970: at(900).timeIntervalSince1970 + 0.000_437))
    try await f.service.toggleDone(todo.id)
    #expect(try await f.todo(todo.id)?.doneAt == at(900))
  }

  // MARK: - 루틴

  @Test func acceptCreatesTodoWithDeterministicIdAndCopiesFields() async throws {
    let f = Fixture()
    let category = uuid(5)
    let routine = newRoutine(categoryId: category)
    try await f.service.save(routine: routine)
    f.clock.set(at(100))

    let todo = try await f.service.accept(routine: routine, on: nextDay)

    #expect(todo.id == DeterministicID.routineTodo(routineId: routine.id, date: nextDay))
    #expect(todo.title == routine.title)
    #expect(todo.memo == routine.memo)
    #expect(todo.categoryId == category)
    #expect(todo.routineId == routine.id)
    #expect(todo.date == nextDay)
    #expect(!todo.isDone)
    #expect(todo.doneAt == nil)
    #expect(todo.deletedAt == nil)
    #expect(todo.createdAt == at(100))
    #expect(todo.updatedAt == at(100))
    #expect(try await f.todo(todo.id) == todo)
    // 결정했으니 후보에서 빠진다.
    #expect(try await f.service.day(nextDay).candidates.isEmpty)
    #expect(try await f.service.day(nextDay).totalCount == 1)
  }

  @Test func acceptUsesTheContractVectorForId() async throws {
    let f = Fixture()
    let routine = Routine(
      id: UUID(uuidString: "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b")!, title: "r", memo: nil, categoryId: nil,
      weekdays: Array(1...7), startDate: day, sortOrder: 0, isActive: true, createdAt: at(0), updatedAt: at(0))
    let todo = try await f.service.accept(routine: routine, on: day)
    #expect(todo.id == UUID(uuidString: "bf84153c-1d2b-50b8-acf4-221ed950b28f")!)
    try await f.service.skip(routine: routine, on: nextDay)
    let skipID = try #require(await f.store.fetchAll().routineSkips.first).id
    #expect(skipID == DeterministicID.routineSkip(routineId: routine.id, date: nextDay))
  }

  @Test func acceptTwiceCreatesOneTodo() async throws {
    let f = Fixture()
    let routine = newRoutine()
    try await f.service.save(routine: routine)
    f.clock.set(at(100))
    let first = try await f.service.accept(routine: routine, on: day)
    f.clock.set(at(200))
    let second = try await f.service.accept(routine: routine, on: day)

    #expect(second == first)  // 두 번째 호출은 아무것도 바꾸지 않는다
    #expect(await f.store.fetchAll().todos == [first])
    #expect(await f.store.pending(limit: 10).todos == [first])
  }

  @Test func acceptedTodoGetsNextSortOrder() async throws {
    let f = Fixture()
    let routine = newRoutine(categoryId: uuid(5))
    _ = try await f.service.addTodo(title: "a", date: day, categoryId: uuid(5))
    let accepted = try await f.service.accept(routine: routine, on: day)
    #expect(accepted.sortOrder == 1)
  }

  @Test func acceptedTodoStaysDecidedAfterPostponeAndDelete() async throws {
    let f = Fixture()
    let routine = newRoutine()
    try await f.service.save(routine: routine)
    let todo = try await f.service.accept(routine: routine, on: day)
    try await f.service.postpone(todo.id, to: nextDay)
    #expect(todo.id == (try #require(try await f.todo(todo.id))).id)  // id는 그대로
    #expect(try await f.service.day(day).candidates.isEmpty)  // 미뤄도 원래 날짜는 결정한 채로 있다

    try await f.service.delete(todo: todo.id)
    #expect(try await f.service.day(day).candidates.isEmpty)  // 지워도 되살아나지 않는다
    // 삭제된 결정을 다시 받아들이는 것은 막는다(삭제 취소는 없다).
    await #expect(throws: TodoServiceError.alreadyDecided) { try await f.service.accept(routine: routine, on: day) }
    #expect(try await f.todo(todo.id)?.deletedAt != nil)
    await #expect(throws: TodoServiceError.alreadyDecided) { try await f.service.skip(routine: routine, on: day) }
  }

  @Test func skipCreatesSkipWithDeterministicId() async throws {
    let f = Fixture()
    let routine = newRoutine()
    try await f.service.save(routine: routine)
    #expect(try await f.service.day(day).candidates.map(\.id) == [routine.id])
    f.clock.set(at(100))

    try await f.service.skip(routine: routine, on: day)

    let skips = await f.store.fetchAll().routineSkips
    #expect(skips.count == 1)
    let skip = try #require(skips.first)
    #expect(skip.id == DeterministicID.routineSkip(routineId: routine.id, date: day))
    #expect(skip.routineId == routine.id)
    #expect(skip.date == day)
    #expect(skip.createdAt == at(100))
    #expect(skip.updatedAt == at(100))
    #expect(skip.deletedAt == nil)
    #expect(try await f.service.day(day).candidates.isEmpty)
    #expect(await f.store.fetchAll().todos.isEmpty)  // 건너뛰기는 할 일을 만들지 않는다
  }

  @Test func skipTwiceCreatesOneSkipAndAcceptAfterSkipThrows() async throws {
    let f = Fixture()
    let routine = newRoutine()
    try await f.service.skip(routine: routine, on: day)
    let first = await f.store.fetchAll().routineSkips
    f.clock.set(at(500))
    try await f.service.skip(routine: routine, on: day)
    #expect(await f.store.fetchAll().routineSkips == first)

    await #expect(throws: TodoServiceError.alreadyDecided) { try await f.service.accept(routine: routine, on: day) }
    #expect(await f.store.fetchAll().todos.isEmpty)
  }

  @Test func skipAfterAcceptThrows() async throws {
    let f = Fixture()
    let routine = newRoutine()
    _ = try await f.service.accept(routine: routine, on: day)
    await #expect(throws: TodoServiceError.alreadyDecided) { try await f.service.skip(routine: routine, on: day) }
    #expect(await f.store.fetchAll().routineSkips.isEmpty)
  }

  // MARK: - 카테고리·루틴 저장

  @Test func saveCategoryValidatesAndKeepsCreatedAt() async throws {
    let f = Fixture()
    try await f.service.save(category: newCategory(name: "  공부  "))
    #expect(try await f.category(uuid(1))?.name == "공부")

    for name in ["", "   ", String(repeating: "가", count: 51)] {
      await #expect(throws: TodoServiceError.invalidCategoryName) {
        try await f.service.save(category: newCategory(2, name: name))
      }
    }
    try await f.service.save(category: newCategory(3, name: String(repeating: "가", count: 50)))

    for color in ["#f2c94c", "F2C94C", "#F2C94", "#F2C94CC", "#GGGGGG", "", "#F2C94 "] {
      await #expect(throws: TodoServiceError.invalidColor) {
        try await f.service.save(category: newCategory(4, color: color))
      }
    }
    #expect(await f.store.fetchAll().categories.count == 2)  // 거절된 것은 저장되지 않았다

    f.clock.set(at(300))
    var again = newCategory(name: "운동")
    again = ThinkTodoCore.Category(
      id: again.id, name: again.name, color: "#6FCF97", sortOrder: 9, createdAt: at(12_345), updatedAt: at(0))
    try await f.service.save(category: again)
    let stored = try #require(try await f.category(uuid(1)))
    #expect(stored.name == "운동")
    #expect(stored.color == "#6FCF97")
    #expect(stored.sortOrder == 9)
    #expect(stored.createdAt == at(0))  // 만든 시각은 처음 저장한 값을 지킨다
    #expect(stored.updatedAt == at(300))
  }

  @Test func saveRoutineValidatesWeekdaysAndTitle() async throws {
    let f = Fixture()
    for weekdays in [[], [0], [8], [2, 1], [1, 1], [1, 2, 2], [-1, 3], [1, 2, 3, 4, 5, 6, 7, 8]] {
      await #expect(throws: TodoServiceError.invalidWeekdays) {
        try await f.service.save(routine: newRoutine(weekdays: weekdays))
      }
    }
    for title in ["", "  ", String(repeating: "a", count: 201)] {
      await #expect(throws: TodoServiceError.invalidTitle) {
        try await f.service.save(routine: newRoutine(title: title))
      }
    }
    #expect(await f.store.fetchAll().routines.isEmpty)

    try await f.service.save(routine: newRoutine(title: "  달리기 ", weekdays: [1, 3, 5, 7]))
    let stored = try #require(try await f.routine(uuid(201)))
    #expect(stored.title == "달리기")
    #expect(stored.weekdays == [1, 3, 5, 7])
  }

  @Test func savedRoutineAppearsAsCandidateOnMatchingWeekdayOnly() async throws {
    let f = Fixture()
    try await f.service.save(routine: newRoutine(weekdays: [2]))  // 화요일만
    #expect(try await f.service.day(day).candidates.count == 1)  // 2026-12-01은 화요일
    #expect(try await f.service.day(nextDay).candidates.isEmpty)
  }

  @Test func savingDeletedCategoryOrRoutineThrowsNotFound() async throws {
    let f = Fixture()
    let category = newCategory()
    try await f.service.save(category: category)
    try await f.service.delete(category: category.id)
    await #expect(throws: TodoServiceError.notFound) { try await f.service.save(category: category) }
    await #expect(throws: TodoServiceError.notFound) { try await f.service.delete(category: uuid(99)) }

    let routine = newRoutine()
    try await f.service.save(routine: routine)
    try await f.service.delete(routine: routine.id)
    await #expect(throws: TodoServiceError.notFound) { try await f.service.save(routine: routine) }
    await #expect(throws: TodoServiceError.notFound) { try await f.service.delete(routine: uuid(99)) }
    #expect(try await f.category(category.id)?.deletedAt != nil)
    #expect(try await f.routine(routine.id)?.deletedAt != nil)
  }

  @Test func saveRejectsRecordsAlreadyMarkedDeleted() async throws {
    let f = Fixture()
    var category = newCategory()
    category.deletedAt = at(0)
    await #expect(throws: TodoServiceError.cannotSetDeletedAt) { try await f.service.save(category: category) }
    var routine = newRoutine()
    routine.deletedAt = at(0)
    await #expect(throws: TodoServiceError.cannotSetDeletedAt) { try await f.service.save(routine: routine) }
    #expect(await f.store.fetchAll().isEmpty)
  }

  @Test func deletingCategoryKeepsTodos() async throws {
    let f = Fixture()
    let category = newCategory()
    try await f.service.save(category: category)
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: category.id)
    f.clock.set(at(100))

    try await f.service.delete(category: category.id)

    // 할 일은 그대로이고(건드리지 않았다), 화면에서는 미분류로 보인다.
    #expect(try await f.todo(todo.id) == todo)
    let snapshot = try await f.service.day(day)
    #expect(snapshot.groups.count == 1)
    #expect(snapshot.groups.first?.category == nil)
    #expect(snapshot.groups.first?.todos == [todo])
    #expect(try await f.category(category.id)?.deletedAt == at(100))
  }

  @Test func deletingRoutineKeepsAcceptedTodos() async throws {
    let f = Fixture()
    let routine = newRoutine()
    try await f.service.save(routine: routine)
    let todo = try await f.service.accept(routine: routine, on: day)
    try await f.service.delete(routine: routine.id)
    #expect(try await f.todo(todo.id) == todo)
    #expect(try await f.service.day(nextDay).candidates.isEmpty)  // 삭제된 루틴은 후보가 아니다
  }

  // MARK: - 바꾼 필드만 반영하는 카테고리·루틴 수정 (`update(from:to:)`)

  @Test func categoryUpdateAppliesOnlyChangedFieldsToTheFreshRecord() async throws {
    let f = Fixture()
    try await f.service.save(category: newCategory())
    let opened = try #require(try await f.category(uuid(1)))

    // 시트를 연 뒤 다른 기기가 색과 순서를 바꿨다(동기화로 들어왔다고 보고 `save`로 흉내 낸다).
    f.clock.set(at(100))
    var otherDevice = opened
    otherDevice.color = "#6FCF97"
    otherDevice.sortOrder = 9
    try await f.service.save(category: otherDevice)

    f.clock.set(at(500))
    var edited = opened
    edited.name = "  운동 "
    #expect(try await f.service.update(from: opened, to: edited))

    let stored = try #require(try await f.category(uuid(1)))
    #expect(stored.name == "운동")
    #expect(stored.color == "#6FCF97", "손대지 않은 색은 열 때의 값으로 되돌리지 않는다")
    #expect(stored.sortOrder == 9, "순서는 편집 대상이 아니라 저장된 값을 지킨다")
    #expect(stored.createdAt == opened.createdAt)
    #expect(stored.deletedAt == nil)
    #expect(stored.updatedAt == at(500))
  }

  @Test func categoryUpdateKeepsAnotherDevicesNameWhenOnlyColorIsEdited() async throws {
    let f = Fixture()
    try await f.service.save(category: newCategory())
    let opened = try #require(try await f.category(uuid(1)))
    f.clock.set(at(100))
    var otherDevice = opened
    otherDevice.name = "다른 기기"
    try await f.service.save(category: otherDevice)

    // 이름 칸에는 공백만 덧붙었고(바뀐 것이 아니다) 색만 골랐다.
    f.clock.set(at(500))
    var edited = opened
    edited.name = "공부  "
    edited.color = "#6FCF97"
    #expect(try await f.service.update(from: opened, to: edited))

    let stored = try #require(try await f.category(uuid(1)))
    #expect(stored.name == "다른 기기")
    #expect(stored.color == "#6FCF97")
    #expect(stored.updatedAt == at(500))
  }

  @Test func categoryUpdateWithNothingChangedWritesNothing() async throws {
    let f = Fixture()
    try await f.service.save(category: newCategory())
    let opened = try #require(try await f.category(uuid(1)))
    f.clock.set(at(500))

    #expect(try await f.service.update(from: opened, to: opened) == false)
    #expect(try await f.category(uuid(1)) == opened, "updatedAt도 그대로다")

    // 편집 대상이 아닌 칸(순서)만 달라도 쓰지 않는다.
    var sortOnly = opened
    sortOnly.sortOrder = 7
    #expect(try await f.service.update(from: opened, to: sortOnly) == false)
    #expect(try await f.category(uuid(1)) == opened)

    // 다른 기기가 같은 값을 먼저 넣었으면 다시 쓰지 않는다.
    f.clock.set(at(600))
    var otherDevice = opened
    otherDevice.color = "#6FCF97"
    try await f.service.save(category: otherDevice)
    f.clock.set(at(900))
    #expect(try await f.service.update(from: opened, to: otherDevice) == false)
    #expect(try await f.category(uuid(1))?.updatedAt == at(600))
  }

  @Test func categoryUpdateTreatsWhitespaceOnlyNameEditAsUnchanged() async throws {
    let f = Fixture()
    try await f.service.save(category: newCategory())
    let opened = try #require(try await f.category(uuid(1)))
    f.clock.set(at(100))
    var otherDevice = opened
    otherDevice.name = "다른 기기"
    try await f.service.save(category: otherDevice)
    let before = try #require(try await f.category(uuid(1)))

    f.clock.set(at(500))
    var edited = opened
    edited.name = " 공부"
    #expect(try await f.service.update(from: opened, to: edited) == false)
    #expect(try await f.category(uuid(1)) == before, "공백만 덧붙인 이름으로 다른 기기의 이름을 덮지 않는다")
  }

  @Test func categoryUpdateOnADeletedOrUnknownCategoryThrowsNotFound() async throws {
    let f = Fixture()
    try await f.service.save(category: newCategory())
    let opened = try #require(try await f.category(uuid(1)))
    f.clock.set(at(100))
    try await f.service.delete(category: opened.id)
    let tombstone = try #require(try await f.category(uuid(1)))

    var edited = opened
    edited.name = "운동"
    await #expect(throws: TodoServiceError.notFound) { try await f.service.update(from: opened, to: edited) }
    #expect(try await f.category(uuid(1)) == tombstone, "되살리지 않는다")

    let unknown = newCategory(99)
    var unknownEdited = unknown
    unknownEdited.name = "x"
    await #expect(throws: TodoServiceError.notFound) {
      try await f.service.update(from: unknown, to: unknownEdited)
    }
    #expect(try await f.category(uuid(99)) == nil)
  }

  @Test func categoryUpdateUsesTheOriginalsId() async throws {
    let f = Fixture()
    try await f.service.save(category: newCategory())
    let opened = try #require(try await f.category(uuid(1)))
    f.clock.set(at(500))

    let edited = ThinkTodoCore.Category(
      id: uuid(9), name: "운동", color: opened.color, sortOrder: opened.sortOrder,
      createdAt: opened.createdAt, updatedAt: opened.updatedAt)
    #expect(try await f.service.update(from: opened, to: edited))

    #expect(try await f.category(uuid(1))?.name == "운동")
    #expect(try await f.category(uuid(9)) == nil)
  }

  @Test func categoryUpdateMarksTheRecordUnsentOnlyWhenItWrites() async throws {
    let f = Fixture()
    try await f.service.save(category: newCategory())
    let opened = try #require(try await f.category(uuid(1)))
    await f.store.markPushed(await f.store.pending(limit: 10))  // 서버에 보낸 상태로 만든다
    #expect(await f.store.pending(limit: 10).isEmpty)

    f.clock.set(at(500))
    #expect(try await f.service.update(from: opened, to: opened) == false)
    #expect(await f.store.pending(limit: 10).isEmpty, "쓰지 않았으니 미전송이 되지 않는다")

    var edited = opened
    edited.color = "#6FCF97"
    #expect(try await f.service.update(from: opened, to: edited))
    let stored = try #require(try await f.category(uuid(1)))
    #expect(await f.store.pending(limit: 10).categories == [stored])
  }

  @Test func categoryUpdateValidatesOnlyChangedFieldsAndLeavesStoreUntouched() async throws {
    let f = Fixture()
    try await f.service.save(category: newCategory())
    let opened = try #require(try await f.category(uuid(1)))
    f.clock.set(at(500))

    for name in ["  ", String(repeating: "가", count: 51)] {
      var edited = opened
      edited.name = name
      await #expect(throws: TodoServiceError.invalidCategoryName) { try await f.service.update(from: opened, to: edited) }
    }
    var badColor = opened
    badColor.color = "#f2c94c"
    await #expect(throws: TodoServiceError.invalidColor) { try await f.service.update(from: opened, to: badColor) }

    // 유효한 이름과 무효한 색을 함께 바꾸면 이름도 쓰지 않는다.
    var both = opened
    both.name = "운동"
    both.color = "bad"
    await #expect(throws: TodoServiceError.invalidColor) { try await f.service.update(from: opened, to: both) }
    #expect(try await f.category(uuid(1)) == opened)

    // 색을 건드리지 않았으면 색 검사는 없다(열 때 이미 있던 값이 검사에 걸려도 이름은 저장된다).
    var invalidAtOpen = opened
    invalidAtOpen.color = "bad"
    var nameOnly = invalidAtOpen
    nameOnly.name = "운동"
    #expect(try await f.service.update(from: invalidAtOpen, to: nameOnly))
    let stored = try #require(try await f.category(uuid(1)))
    #expect(stored.name == "운동")
    #expect(stored.color == opened.color)
  }

  @Test func routineUpdateAppliesOnlyChangedFieldsToTheFreshRecord() async throws {
    let f = Fixture()
    try await f.service.save(routine: newRoutine(categoryId: uuid(5)))
    let opened = try #require(try await f.routine(uuid(201)))

    // 시트를 연 뒤 다른 기기가 메모, 요일, 시작일, 켜기/끄기, 순서를 바꿨다.
    f.clock.set(at(100))
    var otherDevice = opened
    otherDevice.memo = "다른 메모"
    otherDevice.weekdays = [2, 4]
    otherDevice.startDate = nextDay
    otherDevice.isActive = false
    otherDevice.sortOrder = 9
    try await f.service.save(routine: otherDevice)

    // 사용자는 제목을 고치고 카테고리를 미분류(nil)로 바꿨다.
    f.clock.set(at(500))
    var edited = opened
    edited.title = "  달리기 "
    edited.categoryId = nil
    #expect(try await f.service.update(from: opened, to: edited))

    let stored = try #require(try await f.routine(uuid(201)))
    #expect(stored.title == "달리기")
    #expect(stored.categoryId == nil)
    #expect(stored.memo == "다른 메모", "손대지 않은 칸은 열 때의 값으로 되돌리지 않는다")
    #expect(stored.weekdays == [2, 4])
    #expect(stored.startDate == nextDay)
    #expect(!stored.isActive)
    #expect(stored.sortOrder == 9, "순서는 편집 대상이 아니라 저장된 값을 지킨다")
    #expect(stored.createdAt == opened.createdAt)
    #expect(stored.deletedAt == nil)
    #expect(stored.updatedAt == at(500))
  }

  @Test func routineUpdateAppliesEditedMemoWeekdaysStartDateAndActiveFlag() async throws {
    let f = Fixture()
    try await f.service.save(routine: newRoutine())
    let opened = try #require(try await f.routine(uuid(201)))

    // 시트를 연 뒤 다른 기기가 제목과 카테고리를 바꿨다.
    f.clock.set(at(100))
    var otherDevice = opened
    otherDevice.title = "다른 기기"
    otherDevice.categoryId = uuid(6)
    try await f.service.save(routine: otherDevice)

    f.clock.set(at(500))
    var edited = opened
    edited.memo = nil
    edited.weekdays = [1, 3, 5]
    edited.startDate = nextDay
    edited.isActive = false
    #expect(try await f.service.update(from: opened, to: edited))

    let stored = try #require(try await f.routine(uuid(201)))
    #expect(stored.memo == nil)
    #expect(stored.weekdays == [1, 3, 5])
    #expect(stored.startDate == nextDay)
    #expect(!stored.isActive)
    #expect(stored.title == "다른 기기", "손대지 않은 제목은 열 때의 값으로 되돌리지 않는다")
    #expect(stored.categoryId == uuid(6), "손대지 않은 카테고리도 마찬가지다")
    #expect(stored.updatedAt == at(500))

    // 카테고리를 미분류에서 다시 고르는 것도 바뀐 칸이다.
    f.clock.set(at(600))
    var withCategory = stored
    withCategory.categoryId = nil
    var picked = withCategory
    picked.categoryId = uuid(5)
    #expect(try await f.service.update(from: withCategory, to: picked))
    #expect(try await f.routine(uuid(201))?.categoryId == uuid(5))
  }

  @Test func routineUpdateWithNothingChangedWritesNothing() async throws {
    let f = Fixture()
    try await f.service.save(routine: newRoutine(categoryId: uuid(5)))
    let opened = try #require(try await f.routine(uuid(201)))
    f.clock.set(at(500))

    #expect(try await f.service.update(from: opened, to: opened) == false)
    #expect(try await f.routine(uuid(201)) == opened, "updatedAt도 그대로다")

    // 편집 대상이 아닌 칸(순서)만 달라도 쓰지 않는다.
    var sortOnly = opened
    sortOnly.sortOrder = 7
    #expect(try await f.service.update(from: opened, to: sortOnly) == false)
    #expect(try await f.routine(uuid(201)) == opened)

    // 다른 기기가 같은 값을 먼저 넣었으면 다시 쓰지 않는다.
    f.clock.set(at(600))
    var otherDevice = opened
    otherDevice.isActive = false
    try await f.service.save(routine: otherDevice)
    f.clock.set(at(900))
    #expect(try await f.service.update(from: opened, to: otherDevice) == false)
    #expect(try await f.routine(uuid(201))?.updatedAt == at(600))
  }

  @Test func routineUpdateTreatsWhitespaceOnlyTitleEditAsUnchanged() async throws {
    let f = Fixture()
    try await f.service.save(routine: newRoutine())
    let opened = try #require(try await f.routine(uuid(201)))
    f.clock.set(at(100))
    var otherDevice = opened
    otherDevice.title = "다른 기기"
    try await f.service.save(routine: otherDevice)
    let before = try #require(try await f.routine(uuid(201)))

    f.clock.set(at(500))
    var edited = opened
    edited.title = "운동  "
    #expect(try await f.service.update(from: opened, to: edited) == false)
    #expect(try await f.routine(uuid(201)) == before, "공백만 덧붙인 제목으로 다른 기기의 제목을 덮지 않는다")
  }

  @Test func routineUpdateOnADeletedOrUnknownRoutineThrowsNotFound() async throws {
    let f = Fixture()
    try await f.service.save(routine: newRoutine())
    let opened = try #require(try await f.routine(uuid(201)))
    f.clock.set(at(100))
    try await f.service.delete(routine: opened.id)
    let tombstone = try #require(try await f.routine(uuid(201)))

    var edited = opened
    edited.title = "달리기"
    await #expect(throws: TodoServiceError.notFound) { try await f.service.update(from: opened, to: edited) }
    #expect(try await f.routine(uuid(201)) == tombstone, "되살리지 않는다")

    let unknown = newRoutine(99)
    var unknownEdited = unknown
    unknownEdited.title = "x"
    await #expect(throws: TodoServiceError.notFound) {
      try await f.service.update(from: unknown, to: unknownEdited)
    }
    #expect(try await f.routine(uuid(299)) == nil)
  }

  @Test func routineUpdateUsesTheOriginalsId() async throws {
    let f = Fixture()
    try await f.service.save(routine: newRoutine())
    let opened = try #require(try await f.routine(uuid(201)))
    f.clock.set(at(500))

    let edited = Routine(
      id: uuid(209), title: "달리기", memo: opened.memo, categoryId: opened.categoryId, weekdays: opened.weekdays,
      startDate: opened.startDate, sortOrder: opened.sortOrder, isActive: opened.isActive,
      createdAt: opened.createdAt, updatedAt: opened.updatedAt)
    #expect(try await f.service.update(from: opened, to: edited))

    #expect(try await f.routine(uuid(201))?.title == "달리기")
    #expect(try await f.routine(uuid(209)) == nil)
  }

  @Test func routineUpdateMarksTheRecordUnsentOnlyWhenItWrites() async throws {
    let f = Fixture()
    try await f.service.save(routine: newRoutine())
    let opened = try #require(try await f.routine(uuid(201)))
    await f.store.markPushed(await f.store.pending(limit: 10))  // 서버에 보낸 상태로 만든다
    #expect(await f.store.pending(limit: 10).isEmpty)

    f.clock.set(at(500))
    #expect(try await f.service.update(from: opened, to: opened) == false)
    #expect(await f.store.pending(limit: 10).isEmpty, "쓰지 않았으니 미전송이 되지 않는다")

    var edited = opened
    edited.isActive = false
    #expect(try await f.service.update(from: opened, to: edited))
    let stored = try #require(try await f.routine(uuid(201)))
    #expect(await f.store.pending(limit: 10).routines == [stored])
  }

  @Test func routineUpdateValidatesOnlyChangedFieldsAndLeavesStoreUntouched() async throws {
    let f = Fixture()
    try await f.service.save(routine: newRoutine())
    let opened = try #require(try await f.routine(uuid(201)))
    f.clock.set(at(500))

    for title in ["  ", String(repeating: "a", count: 201)] {
      var edited = opened
      edited.title = title
      await #expect(throws: TodoServiceError.invalidTitle) { try await f.service.update(from: opened, to: edited) }
    }
    for weekdays in [[], [2, 1], [1, 1], [0], [8]] {
      var edited = opened
      edited.weekdays = weekdays
      await #expect(throws: TodoServiceError.invalidWeekdays) { try await f.service.update(from: opened, to: edited) }
    }
    var nulMemo = opened
    nulMemo.memo = "a\u{0}b"
    await #expect(throws: TodoServiceError.invalidMemo) { try await f.service.update(from: opened, to: nulMemo) }
    var badDate = opened
    badDate.startDate = CalendarDate(year: 10_000, month: 1, day: 1)
    await #expect(throws: TodoServiceError.invalidDate) { try await f.service.update(from: opened, to: badDate) }

    // 유효한 제목과 무효한 요일을 함께 바꾸면 제목도 쓰지 않는다.
    var both = opened
    both.title = "달리기"
    both.weekdays = []
    await #expect(throws: TodoServiceError.invalidWeekdays) { try await f.service.update(from: opened, to: both) }
    #expect(try await f.routine(uuid(201)) == opened)

    // 요일을 건드리지 않았으면 요일 검사는 없다(열 때 이미 있던 값이 검사에 걸려도 메모는 저장된다).
    var invalidAtOpen = opened
    invalidAtOpen.weekdays = []
    var memoOnly = invalidAtOpen
    memoOnly.memo = "새 메모"
    #expect(try await f.service.update(from: invalidAtOpen, to: memoOnly))
    let stored = try #require(try await f.routine(uuid(201)))
    #expect(stored.memo == "새 메모")
    #expect(stored.weekdays == opened.weekdays)
  }

  // MARK: - 화면 데이터

  @Test func dayGroupsTodosAndShowsCandidates() async throws {
    let f = Fixture()
    let category = newCategory()
    try await f.service.save(category: category)
    try await f.service.save(routine: newRoutine())
    _ = try await f.service.addTodo(title: "a", date: day, categoryId: category.id)
    _ = try await f.service.addTodo(title: "b", date: day, categoryId: nil)

    let snapshot = try await f.service.day(day)
    #expect(snapshot.date == day)
    #expect(snapshot.groups.map { $0.category?.id } == [category.id, nil])
    #expect(snapshot.candidates.count == 1)
    #expect(snapshot.totalCount == 2)  // 후보는 개수에 들어가지 않는다
    #expect(snapshot.doneCount == 0)
  }

  @Test func pastTodosReadsFromTheStore() async throws {
    let f = Fixture()
    _ = try await f.service.addTodo(title: "어제", date: day.adding(days: -1), categoryId: nil)
    _ = try await f.service.addTodo(title: "오늘", date: day, categoryId: nil)

    let past = try await f.service.pastTodos(before: day)
    #expect(past.map(\.todo.title) == ["어제"])
  }

  @Test func categoriesListsLiveOnesInStableOrder() async throws {
    let f = Fixture()
    #expect(try await f.service.categories().isEmpty)

    func made(_ n: Int, order: Int, created: Int) -> ThinkTodoCore.Category {
      ThinkTodoCore.Category(
        id: uuid(n), name: "c\(n)", color: "#F2C94C", sortOrder: order, createdAt: at(created), updatedAt: at(0))
    }
    // sortOrder, createdAt, id 순이다. 2와 1은 sortOrder와 createdAt이 같아 id로 가른다.
    for category in [
      made(3, order: 2, created: 0), made(2, order: 1, created: 50), made(1, order: 1, created: 50),
      made(4, order: 1, created: 10), made(5, order: 0, created: 0),
    ] {
      try await f.service.save(category: category)
    }
    try await f.service.delete(category: uuid(5))

    #expect(try await f.service.categories().map(\.id) == [uuid(4), uuid(1), uuid(2), uuid(3)])
  }

  @Test func routinesListsLiveOnesInStableOrder() async throws {
    let f = Fixture()
    #expect(try await f.service.routines().isEmpty)

    func made(_ n: Int, order: Int, created: Int) -> Routine {
      Routine(
        id: uuid(200 + n), title: "r\(n)", memo: nil, categoryId: nil, weekdays: Array(1...7), startDate: day,
        sortOrder: order, isActive: n != 2, createdAt: at(created), updatedAt: at(0))
    }
    for routine in [
      made(3, order: 2, created: 0), made(2, order: 1, created: 50), made(1, order: 1, created: 50),
      made(4, order: 1, created: 10), made(5, order: 0, created: 0),
    ] {
      try await f.service.save(routine: routine)
    }
    try await f.service.delete(routine: uuid(205))

    // 꺼 둔 루틴(2)도 관리 화면에는 나와야 하므로 목록에 남는다. 삭제된 것만 빠진다.
    let listed = try await f.service.routines()
    #expect(listed.map(\.id) == [uuid(204), uuid(201), uuid(202), uuid(203)])
    #expect(listed.first { $0.id == uuid(202) }?.isActive == false)
  }

  // MARK: dayView: 옛 경로(day, categories, pastTodos)와 같은 값을 내야 한다

  /// 옛 경로 세 호출의 결과와 `dayView`의 세 값이 같은가. 날짜와 지난 범위를 여러 가지로 본다.
  private func expectDayViewMatchesOldPath(_ service: TodoService, sourceLocation: SourceLocation = #_sourceLocation)
    async throws
  {
    let dates = [day, day.adding(days: -1), day.adding(days: 1), day.adding(days: 3), day.adding(days: -20)]
    for date in dates {
      for pastDays in [nil, 0, 1, 14, 30] as [Int?] {
        let view = try await service.dayView(date, pastDays: pastDays)
        #expect(
          view.snapshot == (try await service.day(date)), "snapshot \(date) \(String(describing: pastDays))",
          sourceLocation: sourceLocation)
        #expect(view.categories == (try await service.categories()), "categories", sourceLocation: sourceLocation)
        let expectedPast: [PastTodo]
        if let pastDays {
          expectedPast = try await service.pastTodos(before: date, days: pastDays)
        } else {
          expectedPast = []
        }
        #expect(
          view.past == expectedPast, "past \(date) \(String(describing: pastDays))", sourceLocation: sourceLocation)
      }
    }
  }

  @Test(arguments: DayViewScenario.allCases)
  func dayViewMatchesTheThreeSeparateReads(scenario: DayViewScenario) async throws {
    let f = Fixture()
    try await seedDayViewScenario(scenario, into: f)

    try await expectDayViewMatchesOldPath(f.service)
  }

  @Test func dayViewOfEmptyStoreIsEmpty() async throws {
    let f = Fixture()

    let view = try await f.service.dayView(day, pastDays: PastTodos.windowDays)

    #expect(view.snapshot.groups.isEmpty)
    #expect(view.snapshot.candidates.isEmpty)
    #expect(view.categories.isEmpty)
    #expect(view.past.isEmpty)
  }

  @Test func dayViewWithoutPastDaysLeavesPastEmpty() async throws {
    let f = Fixture()
    _ = try await f.service.addTodo(title: "어제", date: day.adding(days: -1), categoryId: nil)
    _ = try await f.service.addTodo(title: "오늘", date: day, categoryId: nil)

    let view = try await f.service.dayView(day, pastDays: nil)

    #expect(view.past.isEmpty)
    #expect(view.snapshot.totalCount == 1)
  }

  @Test func dayViewReadsOnlyTheTodosItNeeds() async throws {
    let f = Fixture()
    // 그날과 지난 범위 밖의 할 일은 읽지 않는다. 읽은 할 일은 `dates`와 루틴 id로 정해진다.
    let spy = SpyStore(base: f.store)
    let service = TodoService(store: spy, now: { f.clock.now })
    _ = try await service.addTodo(title: "범위 안", date: day.adding(days: -2), categoryId: nil)
    _ = try await service.addTodo(title: "그날", date: day, categoryId: nil)
    _ = try await service.addTodo(title: "범위 밖", date: day.adding(days: -40), categoryId: nil)
    _ = try await service.addTodo(title: "먼 훗날", date: day.adding(days: 40), categoryId: nil)
    try await service.save(routine: newRoutine())
    spy.reset()

    _ = try await service.dayView(day, pastDays: 14)

    let calls = spy.calls
    #expect(calls.fetchAll == 0)
    #expect(calls.fetchReference == 1)
    #expect(calls.fetchTodos.count == 1)
    let request = try #require(calls.fetchTodos.first)
    #expect(Set(request.dates) == Set([day] + (1...14).map { day.adding(days: -$0) }))
    #expect(request.ids == [DeterministicID.routineTodo(routineId: newRoutine().id, date: day)])
  }

  @Test func monthProgressExcludesCandidatesAndDeleted() async throws {
    let f = Fixture()
    let dec = { (d: Int) in CalendarDate(year: 2026, month: 12, day: d) }
    try await f.service.save(routine: newRoutine())  // 매일 후보가 된다

    let a = try await f.service.addTodo(title: "a", date: dec(1), categoryId: nil)
    _ = try await f.service.addTodo(title: "b", date: dec(1), categoryId: nil)
    try await f.service.toggleDone(a.id)
    let gone = try await f.service.addTodo(title: "gone", date: dec(2), categoryId: nil)
    try await f.service.delete(todo: gone.id)  // 삭제된 것만 있는 날은 나오지 않는다
    _ = try await f.service.addTodo(title: "c", date: dec(3), categoryId: nil)
    let accepted = try await f.service.accept(routine: newRoutine(), on: dec(5))  // 받아들인 후보는 할 일이다
    try await f.service.toggleDone(accepted.id)
    _ = try await f.service.addTodo(title: "nov", date: CalendarDate(year: 2026, month: 11, day: 30), categoryId: nil)
    _ = try await f.service.addTodo(title: "jan", date: CalendarDate(year: 2027, month: 1, day: 1), categoryId: nil)

    let progress = try await f.service.monthProgress(year: 2026, month: 12)

    #expect(Set(progress.keys) == [dec(1), dec(3), dec(5)])
    #expect(progress[dec(1)]?.done == 1)
    #expect(progress[dec(1)]?.total == 2)
    #expect(progress[dec(3)]?.done == 0)
    #expect(progress[dec(3)]?.total == 1)
    #expect(progress[dec(5)]?.done == 1)
    #expect(progress[dec(5)]?.total == 1)
    #expect(try await f.service.monthProgress(year: 2026, month: 2).isEmpty)
  }

  @Test func monthProgressOrdersSegmentsByCategoryOrder() async throws {
    let f = Fixture()
    let dec3 = CalendarDate(year: 2026, month: 12, day: 3)
    // 만든 순서(A, B)와 sortOrder(B가 앞)가 다르다. 세그먼트는 sortOrder를 따라야 한다.
    let a = ThinkTodoCore.Category(
      id: uuid(1), name: "A", color: "#56CCF2", sortOrder: 1, createdAt: at(0), updatedAt: at(0))
    let b = ThinkTodoCore.Category(
      id: uuid(2), name: "B", color: "#EB5757", sortOrder: 0, createdAt: at(0), updatedAt: at(0))
    try await f.service.save(category: a)
    try await f.service.save(category: b)

    func add(_ title: String, in categoryId: UUID?, done: Bool) async throws {
      let todo = try await f.service.addTodo(title: title, date: dec3, categoryId: categoryId)
      if done { try await f.service.toggleDone(todo.id) }
    }
    try await add("a1", in: a.id, done: true)
    try await add("a2", in: a.id, done: true)
    try await add("b1", in: b.id, done: true)
    try await add("b2", in: b.id, done: false)
    try await add("u1", in: nil, done: true)

    let progress = try #require(try await f.service.monthProgress(year: 2026, month: 12)[dec3])

    #expect(progress.total == 5)
    #expect(
      progress.segments == [
        .init(colorHex: "#EB5757", done: 1), .init(colorHex: "#56CCF2", done: 2), .init(colorHex: nil, done: 1),
      ])
    #expect(progress.done == 4)
  }

  @Test func monthProgressTreatsDeletedCategoryAsUncategorized() async throws {
    let f = Fixture()
    let category = newCategory(1, color: "#56CCF2")
    try await f.service.save(category: category)
    let inCategory = try await f.service.addTodo(title: "in", date: day, categoryId: category.id)
    let loose = try await f.service.addTodo(title: "loose", date: day, categoryId: nil)
    try await f.service.toggleDone(inCategory.id)
    try await f.service.toggleDone(loose.id)

    let before = try #require(try await f.service.monthProgress(year: 2026, month: 12)[day])
    #expect(before.segments == [.init(colorHex: "#56CCF2", done: 1), .init(colorHex: nil, done: 1)])

    try await f.service.delete(category: category.id)

    // 할 일은 그대로이고 카테고리만 사라진다. 미분류 완료와 합쳐져 nil 세그먼트 하나가 된다.
    let after = try #require(try await f.service.monthProgress(year: 2026, month: 12)[day])
    #expect(after.total == 2)
    #expect(after.segments == [.init(colorHex: nil, done: 2)])
    #expect(after.done == 2)
  }

  @Test func monthProgressWithNothingDoneHasNoSegments() async throws {
    let f = Fixture()
    let category = newCategory(1)
    try await f.service.save(category: category)
    _ = try await f.service.addTodo(title: "a", date: day, categoryId: category.id)
    _ = try await f.service.addTodo(title: "b", date: day, categoryId: nil)

    let progress = try #require(try await f.service.monthProgress(year: 2026, month: 12)[day])

    #expect(progress.total == 2)
    #expect(progress.segments.isEmpty)
    #expect(progress.done == 0)
  }

  // MARK: - 동시 호출, 계약 제약

  @Test func overlappingCallsOnSameServiceAreSerialized() async throws {
    let f = Fixture()
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    let service = f.service

    // 빠르게 연달아 누른 토글. 읽고 쓰는 사이에 끼어들면 짝수 번 눌러도 상태가 안 돌아온다.
    try await withThrowingTaskGroup(of: Void.self) { group in
      for _ in 0..<20 { group.addTask { try await service.toggleDone(todo.id) } }
      try await group.waitForAll()
    }

    let stored = try #require(try await f.todo(todo.id))
    #expect(!stored.isDone)
    #expect(stored.doneAt == nil)
    #expect(stored.updatedAt == at(20))  // 20번 모두 반영되어 1ms씩 올랐다
  }

  @Test func failedCallDoesNotBlockLaterCalls() async throws {
    let f = Fixture()
    for _ in 0..<3 {
      await #expect(throws: TodoServiceError.invalidTitle) {
        try await f.service.addTodo(title: "", date: day, categoryId: nil)
      }
    }
    _ = try await f.service.addTodo(title: "ok", date: day, categoryId: nil)
    #expect(await f.store.fetchAll().todos.count == 1)
  }

  @Test func everyRecordTheServiceWritesSatisfiesContractConstraints() async throws {
    let f = Fixture()
    let category = newCategory(name: " 공부 ")
    try await f.service.save(category: category)
    try await f.service.save(routine: newRoutine(title: " 운동 ", categoryId: category.id, weekdays: [1, 3, 5]))
    let a = try await f.service.addTodo(title: "  a  ", date: day, categoryId: category.id)
    let b = try await f.service.addTodo(title: "b", date: day, categoryId: nil)
    f.clock.set(at(10))
    try await f.service.toggleDone(a.id)
    try await f.service.postpone(b.id, to: nextDay)
    try await f.service.reorder(ids: [b.id, a.id])
    _ = try await f.service.accept(routine: newRoutine(categoryId: category.id), on: day)
    try await f.service.skip(routine: newRoutine(), on: nextDay)
    try await f.service.delete(todo: b.id)

    let all = await f.store.fetchAll()
    for category in all.categories {
      #expect((1...50).contains(category.name.utf16.count))
      #expect(category.name == category.name.trimmingCharacters(in: .whitespacesAndNewlines))
      #expect(isUpperHexColor(category.color))
    }
    for todo in all.todos {
      #expect((1...200).contains(todo.title.utf16.count))
      #expect(todo.title == todo.title.trimmingCharacters(in: .whitespacesAndNewlines))
      #expect(todo.isDone == (todo.doneAt != nil))
    }
    for routine in all.routines {
      #expect((1...200).contains(routine.title.utf16.count))
      #expect(!routine.weekdays.isEmpty)
      #expect(routine.weekdays == Array(Set(routine.weekdays)).sorted())
      #expect(routine.weekdays.allSatisfy { (1...7).contains($0) })
    }
    // 보내는 JSON이 형식 제약을 지키는지도 본다: 시각은 밀리초 3자리 문자열로 되돌려도 같은 값이다.
    for stamp in all.todos.map(\.updatedAt) + all.categories.map(\.updatedAt) + all.routines.map(\.updatedAt) {
      #expect(ContractCoding.parseInstant(ContractCoding.formatInstant(stamp)!) == stamp)
    }
    #expect(try ContractCoding.decoder().decode(ChangeSet.self, from: ContractCoding.encoder().encode(all)) == all)
  }

  // MARK: - 서버와 같은 형식 검사 (계약 1장, 6장 7번)

  @Test func nulInTitleNameAndMemoIsRejected() async throws {
    let f = Fixture()
    // NUL 뒤에 결합 문자가 붙거나 맨 앞·맨 뒤에 있어도 놓치지 않는다(Character 단위 비교면 놓친다).
    for title in ["a\u{0}b", "a\u{0}", "\u{0}a", "\u{0}\u{301}"] {
      await #expect(throws: TodoServiceError.invalidTitle) {
        try await f.service.addTodo(title: title, date: day, categoryId: nil)
      }
    }
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)

    var nulTitle = todo
    nulTitle.title = "a\u{0}"
    await #expect(throws: TodoServiceError.invalidTitle) { try await f.service.update(nulTitle) }

    // 메모도 같다. NUL이 아닌 제어 문자(줄바꿈, 탭)는 받는다.
    var nulMemo = todo
    nulMemo.memo = "x\u{0}y"
    await #expect(throws: TodoServiceError.invalidMemo) { try await f.service.update(nulMemo) }
    var multiline = todo
    multiline.memo = "줄1\n줄2\t"
    try await f.service.update(multiline)
    #expect(try await f.todo(todo.id)?.memo == "줄1\n줄2\t")

    await #expect(throws: TodoServiceError.invalidCategoryName) {
      try await f.service.save(category: newCategory(2, name: "a\u{0}"))
    }
    await #expect(throws: TodoServiceError.invalidTitle) {
      try await f.service.save(routine: newRoutine(title: "a\u{0}"))
    }
    var nulRoutineMemo = newRoutine()
    nulRoutineMemo.memo = "\u{0}"
    await #expect(throws: TodoServiceError.invalidMemo) { try await f.service.save(routine: nulRoutineMemo) }
    // 후보를 받아들이면 루틴의 메모가 할 일로 복사되므로 여기서도 막는다.
    await #expect(throws: TodoServiceError.invalidMemo) {
      try await f.service.accept(routine: nulRoutineMemo, on: day)
    }

    let all = await f.store.fetchAll()
    #expect(all.todos.map(\.id) == [todo.id])
    #expect(all.categories.isEmpty)
    #expect(all.routines.isEmpty)
  }

  @Test func sortOrderMustFitInInt32() async throws {
    let f = Fixture()
    let tooBig = Int(Int32.max) + 1
    let tooSmall = Int(Int32.min) - 1

    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    for bad in [tooBig, tooSmall, Int.max, Int.min] {
      var edited = todo
      edited.sortOrder = bad
      await #expect(throws: TodoServiceError.invalidSortOrder) { try await f.service.update(edited) }

      var category = newCategory()
      category.sortOrder = bad
      await #expect(throws: TodoServiceError.invalidSortOrder) { try await f.service.save(category: category) }

      var routine = newRoutine()
      routine.sortOrder = bad
      await #expect(throws: TodoServiceError.invalidSortOrder) { try await f.service.save(routine: routine) }
    }
    #expect(try await f.todo(todo.id) == todo)
    #expect(await f.store.fetchAll().categories.isEmpty)
    #expect(await f.store.fetchAll().routines.isEmpty)

    // 경계와 음수는 받는다.
    for good in [Int(Int32.max), Int(Int32.min), -3, 0] {
      var edited = todo
      edited.sortOrder = good
      try await f.service.update(edited)
      #expect(try await f.todo(todo.id)?.sortOrder == good)

      var category = newCategory()
      category.sortOrder = good
      try await f.service.save(category: category)
      #expect(try await f.category(category.id)?.sortOrder == good)

      var routine = newRoutine()
      routine.sortOrder = good
      try await f.service.save(routine: routine)
      #expect(try await f.routine(routine.id)?.sortOrder == good)
    }
  }

  @Test func weekdaysBeyondInt32AreRejected() async throws {
    let f = Fixture()
    // 1...7 규칙이 이미 32비트 범위를 포함한다. 그래도 서버와 어긋나지 않는지 경계를 고정해 둔다.
    for weekdays in [[Int(Int32.max)], [Int(Int32.max) + 1], [1, Int(Int32.max) + 1], [Int.max], [Int.min]] {
      await #expect(throws: TodoServiceError.invalidWeekdays) {
        try await f.service.save(routine: newRoutine(weekdays: weekdays))
      }
    }
    #expect(await f.store.fetchAll().routines.isEmpty)
  }

  @Test func nextSortOrderNeverExceedsInt32() async throws {
    let f = Fixture()
    var nearLimit = todoNamed(uuid(50))
    nearLimit.sortOrder = Int(Int32.max) - 1
    await f.store.saveLocal(ChangeSet(todos: [nearLimit]))

    // 최댓값까지는 하나씩 오르고, 그 뒤로는 넘지 않고 그대로다.
    let first = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    #expect(first.sortOrder == Int(Int32.max))
    let second = try await f.service.addTodo(title: "b", date: day, categoryId: nil)
    #expect(second.sortOrder == Int(Int32.max))

    // 32비트를 넘는 값이 이미 저장돼 있어도(서버가 보낸 값은 아니다) 넘는 값을 새로 내지 않는다.
    var beyond = todoNamed(uuid(51))
    beyond.date = nextDay
    beyond.sortOrder = Int.max
    await f.store.saveLocal(ChangeSet(todos: [beyond]))
    #expect(try await f.service.addTodo(title: "c", date: nextDay, categoryId: nil).sortOrder == Int(Int32.max))

    // 미루기로 도착한 날의 맨 뒤에 놓을 때도 같다.
    let moving = try await f.service.addTodo(title: "d", date: day.adding(days: 5), categoryId: nil)
    try await f.service.postpone(moving.id, to: nextDay)
    #expect(try await f.todo(moving.id)?.sortOrder == Int(Int32.max))
  }

  @Test func callerSuppliedTimesMustBeInContractRange() async throws {
    let f = Fixture()
    let afterYear9999 = Date(timeIntervalSince1970: 253_402_300_800)  // 10000-01-01T00:00:00Z
    let beforeYear1 = Date(timeIntervalSince1970: -62_135_596_801)  // 0000-12-31T23:59:59Z
    let bad = [afterYear9999, beforeYear1, Date(timeIntervalSince1970: .nan), Date(timeIntervalSince1970: .infinity)]

    // doneAt
    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    for doneAt in bad {
      var edited = todo
      edited.isDone = true
      edited.doneAt = doneAt
      await #expect(throws: TodoServiceError.invalidTimestamp) { try await f.service.update(edited) }
    }
    #expect(try await f.todo(todo.id) == todo)

    // 새로 만드는 카테고리와 루틴의 createdAt
    for createdAt in bad {
      await #expect(throws: TodoServiceError.invalidTimestamp) {
        try await f.service.save(
          category: ThinkTodoCore.Category(
            id: uuid(1), name: "공부", color: "#F2C94C", sortOrder: 1, createdAt: createdAt, updatedAt: at(0)))
      }
      await #expect(throws: TodoServiceError.invalidTimestamp) {
        try await f.service.save(
          routine: Routine(
            id: uuid(201), title: "운동", memo: nil, categoryId: nil, weekdays: [1], startDate: day,
            sortOrder: 1, isActive: true, createdAt: createdAt, updatedAt: at(0)))
      }
    }
    #expect(await f.store.fetchAll().categories.isEmpty)
    #expect(await f.store.fetchAll().routines.isEmpty)

    // 경계(0001-01-01T00:00:00Z, 9999-12-31T23:59:59Z)는 받는다.
    // 초 단위로 고른 이유: Double 시각은 9999년 근처에서 해상도가 수십 µs라 밀리초 값이 한 칸 어긋날 수 있다.
    let first = Date(timeIntervalSince1970: -62_135_596_800)
    let last = Date(timeIntervalSince1970: 253_402_300_799)
    for edge in [first, last] {
      var edited = todo
      edited.isDone = true
      edited.doneAt = edge
      try await f.service.update(edited)
      #expect(try await f.todo(todo.id)?.doneAt == edge)
    }
    try await f.service.save(
      category: ThinkTodoCore.Category(
        id: uuid(1), name: "공부", color: "#F2C94C", sortOrder: 1, createdAt: last, updatedAt: at(0)))
    #expect(try await f.category(uuid(1))?.createdAt == last)

    // 이미 있는 레코드는 저장된 createdAt을 지키므로 넘긴 값은 쓰이지 않는다. 그래서 검사하지도 않는다.
    try await f.service.save(
      category: ThinkTodoCore.Category(
        id: uuid(1), name: "운동", color: "#F2C94C", sortOrder: 1, createdAt: afterYear9999, updatedAt: at(0)))
    #expect(try await f.category(uuid(1))?.createdAt == last)
    #expect(try await f.category(uuid(1))?.name == "운동")
  }

  @Test func datesOutsideContractRangeAreRejectedAtEveryEntrance() async throws {
    let f = Fixture()
    let year10240 = CalendarDate(year: 10_240, month: 5, day: 1)
    let year0 = CalendarDate(year: 0, month: 12, day: 31)
    // 9999-12-31에서 하루만 넘어가도 범위 밖이다. `adding(days:)`는 막지 않으므로 입구에서 거른다.
    let afterLastDay = try #require(CalendarDate("9999-12-31")).adding(days: 1)
    let lastDay = try #require(CalendarDate("9999-12-31"))

    let todo = try await f.service.addTodo(title: "a", date: day, categoryId: nil)
    let routine = newRoutine()
    try await f.service.save(routine: routine)
    let before = await f.store.fetchAll()

    for bad in [year10240, year0, afterLastDay] {
      await #expect(throws: TodoServiceError.invalidDate) {
        try await f.service.addTodo(title: "b", date: bad, categoryId: nil)
      }
      var moved = todo
      moved.date = bad
      await #expect(throws: TodoServiceError.invalidDate) { try await f.service.update(moved) }
      await #expect(throws: TodoServiceError.invalidDate) { try await f.service.postpone(todo.id, to: bad) }
      await #expect(throws: TodoServiceError.invalidDate) { try await f.service.accept(routine: routine, on: bad) }
      await #expect(throws: TodoServiceError.invalidDate) { try await f.service.skip(routine: routine, on: bad) }

      var badStart = newRoutine(2)
      badStart.startDate = bad
      await #expect(throws: TodoServiceError.invalidDate) { try await f.service.save(routine: badStart) }
    }
    #expect(await f.store.fetchAll() == before)

    // 경계의 날짜는 받는다.
    let atLimit = try await f.service.addTodo(title: "c", date: lastDay, categoryId: nil)
    #expect(atLimit.date == lastDay)
    try await f.service.postpone(todo.id, to: CalendarDate(year: 1, month: 1, day: 1))
    #expect(try await f.todo(todo.id)?.date == CalendarDate(year: 1, month: 1, day: 1))
  }
}

/// `dayView`와 옛 경로가 같은지 볼 자료의 모양들(`seedDayViewScenario`).
enum DayViewScenario: String, CaseIterable, Sendable, CustomTestStringConvertible {
  case multipleDates
  case deletedTodos
  case deletedAndUnknownCategories
  case routinesThatApply
  case routineTodoPostponedElsewhere
  case routineTodoDeleted
  case mixedSkips

  var testDescription: String { rawValue }
}

/// 어느 모양이든 깔리는 바탕: 카테고리 둘, 여러 날짜의 할 일(지난 범위 14일의 경계 안팎 포함), 끝낸 것.
private func seedDayViewBase(into f: Fixture) async throws {
  let a = newCategory(1, name: "A")
  let b = newCategory(2, name: "B")
  try await f.service.save(category: b)
  try await f.service.save(category: a)
  var tick = 10
  func add(_ title: String, _ date: CalendarDate, _ category: UUID?) async throws -> Todo {
    tick += 7
    f.clock.set(at(tick))
    return try await f.service.addTodo(title: title, date: date, categoryId: category)
  }
  _ = try await add("오늘 A", day, a.id)
  _ = try await add("오늘 B", day, b.id)
  let todayLoose = try await add("오늘 미분류", day, nil)
  _ = try await add("어제 A", day.adding(days: -1), a.id)
  let yesterdayB = try await add("어제 B", day.adding(days: -1), b.id)
  let older = try await add("닷새 전", day.adding(days: -5), a.id)
  _ = try await add("열나흘 전(경계)", day.adding(days: -14), nil)
  _ = try await add("보름 전(범위 밖)", day.adding(days: -15), a.id)
  _ = try await add("스무 날 전", day.adding(days: -20), b.id)
  _ = try await add("모레", day.adding(days: 2), a.id)
  _ = try await add("사흘 뒤", day.adding(days: 3), nil)
  try await f.service.toggleDone(todayLoose.id)
  try await f.service.toggleDone(yesterdayB.id)
  try await f.service.toggleDone(older.id)
}

private func seedDayViewScenario(_ scenario: DayViewScenario, into f: Fixture) async throws {
  try await seedDayViewBase(into: f)
  func routine(
    _ n: Int, weekdays: [Int] = Array(1...7), start: CalendarDate = day.adding(days: -30), active: Bool = true
  )
    -> Routine
  {
    Routine(
      id: uuid(200 + n), title: "루틴\(n)", memo: nil, categoryId: nil, weekdays: weekdays, startDate: start,
      sortOrder: n, isActive: active, createdAt: at(0), updatedAt: at(0))
  }

  switch scenario {
  case .multipleDates:
    break

  case .deletedTodos:
    let all = try await f.store.fetchAll().todos
    for title in ["오늘 B", "어제 A", "닷새 전", "사흘 뒤", "보름 전(범위 밖)"] {
      try await f.service.delete(todo: try #require(all.first { $0.title == title }).id)
    }

  case .deletedAndUnknownCategories:
    try await f.service.delete(category: uuid(1))
    // 서버에 아직 안 올라와 모르는 카테고리를 가리키는 할 일.
    let stray = Todo(
      id: uuid(900), date: day, title: "모르는 카테고리", memo: nil, categoryId: uuid(77), isDone: false, doneAt: nil,
      sortOrder: 0, routineId: nil, createdAt: at(1), updatedAt: at(1))
    let strayPast = Todo(
      id: uuid(901), date: day.adding(days: -3), title: "지난 모르는 카테고리", memo: nil, categoryId: uuid(77),
      isDone: false, doneAt: nil, sortOrder: 0, routineId: nil, createdAt: at(1), updatedAt: at(1))
    try await f.store.saveLocal(ChangeSet(todos: [stray, strayPast]))

  case .routinesThatApply:
    // 화요일(day): 1은 매일, 2는 화요일만이라 후보. 3(월요일만), 4(꺼 둠), 5(시작 전)는 후보가 아니다.
    for r in [
      routine(1), routine(2, weekdays: [2]), routine(3, weekdays: [1]), routine(4, active: false),
      routine(5, start: day.adding(days: 2)),
    ] {
      try await f.service.save(routine: r)
    }

  case .routineTodoPostponedElsewhere:
    let r1 = routine(1)
    let r2 = routine(2, weekdays: [2])
    try await f.service.save(routine: r1)
    try await f.service.save(routine: r2)
    // 받아들인 뒤 다른 날로 미룬다. 그날에는 더 이상 없지만 결정한 것이라 후보로 돌아오지 않는다.
    let later = try await f.service.accept(routine: r1, on: day)
    try await f.service.postpone(later.id, to: day.adding(days: 3))
    let earlier = try await f.service.accept(routine: r2, on: day)
    try await f.service.postpone(earlier.id, to: day.adding(days: -2))
    let yesterday = try await f.service.accept(routine: r1, on: day.adding(days: -1))
    try await f.service.postpone(yesterday.id, to: day)

  case .routineTodoDeleted:
    let r1 = routine(1)
    let r2 = routine(2, weekdays: [2])
    try await f.service.save(routine: r1)
    try await f.service.save(routine: r2)
    let deleted = try await f.service.accept(routine: r1, on: day)
    try await f.service.delete(todo: deleted.id)
    let pastDeleted = try await f.service.accept(routine: r1, on: day.adding(days: -1))
    try await f.service.delete(todo: pastDeleted.id)
    _ = try await f.service.accept(routine: r2, on: day)

  case .mixedSkips:
    let r1 = routine(1)
    let r2 = routine(2, weekdays: [2])
    let r3 = routine(3, weekdays: [1, 2])
    for r in [r1, r2, r3] { try await f.service.save(routine: r) }
    try await f.service.skip(routine: r1, on: day)
    try await f.service.skip(routine: r2, on: day.adding(days: -1))
    try await f.service.skip(routine: r1, on: day.adding(days: 1))
    _ = try await f.service.accept(routine: r3, on: day.adding(days: -1))
    // 삭제 표시된 건너뛰기도 결정한 것으로 센다.
    let tombstone = RoutineSkip(
      id: DeterministicID.routineSkip(routineId: r2.id, date: day), routineId: r2.id, date: day,
      createdAt: at(1), updatedAt: at(2), deletedAt: at(2))
    try await f.store.saveLocal(ChangeSet(routineSkips: [tombstone]))
  }
}

/// 어떤 읽기가 몇 번, 무엇을 물으며 불렸는지 세는 저장소(테스트 전용). 나머지는 `InMemoryStore`에 맡긴다.
private final class SpyStore: LocalStore {
  struct Calls: Sendable {
    var fetchAll = 0
    var fetchReference = 0
    var fetchTodos: [(dates: [CalendarDate], ids: [UUID])] = []
  }

  private let base: InMemoryStore
  private let state = OSAllocatedUnfairLock(initialState: Calls())

  init(base: InMemoryStore) { self.base = base }

  var calls: Calls { state.withLock { $0 } }
  func reset() { state.withLock { $0 = Calls() } }

  func fetchAll() async throws -> ChangeSet {
    state.withLock { $0.fetchAll += 1 }
    return await base.fetchAll()
  }
  func fetchReference() async throws -> ChangeSet {
    state.withLock { $0.fetchReference += 1 }
    return await base.fetchReference()
  }
  func fetchTodos(dates: [CalendarDate], ids: [UUID]) async throws -> [Todo] {
    state.withLock { $0.fetchTodos.append((dates, ids)) }
    return await base.fetchTodos(dates: dates, ids: ids)
  }
  func saveLocal(_ changes: ChangeSet) async throws { await base.saveLocal(changes) }
  func pending(limit: Int) async throws -> ChangeSet { await base.pending(limit: limit) }
  func markPushed(_ sent: ChangeSet) async throws { await base.markPushed(sent) }
  func mergeRemote(_ changes: ChangeSet) async throws { await base.mergeRemote(changes) }
  func lastPulledSeq() async throws -> Int64 { await base.lastPulledSeq() }
  func setLastPulledSeq(_ seq: Int64) async throws { await base.setLastPulledSeq(seq) }
}

private func todoNamed(_ id: UUID) -> Todo {
  Todo(
    id: id, date: day, title: "x", memo: nil, categoryId: nil, isDone: false, doneAt: nil, sortOrder: 0,
    routineId: nil, createdAt: at(0), updatedAt: at(0))
}

private func isUpperHexColor(_ value: String) -> Bool {
  let bytes = Array(value.utf8)
  guard bytes.count == 7, bytes[0] == UInt8(ascii: "#") else { return false }
  return bytes.dropFirst().allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x41 && $0 <= 0x46) }
}
