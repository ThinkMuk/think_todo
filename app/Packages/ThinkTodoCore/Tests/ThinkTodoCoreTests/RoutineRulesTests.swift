import Foundation
import Testing

@testable import ThinkTodoCore

private let routineId = UUID(uuidString: "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b")!
private let stamp = Date(timeIntervalSince1970: 100)

private func day(_ year: Int, _ month: Int, _ day: Int) -> CalendarDate {
  CalendarDate(year: year, month: month, day: day)
}

// 2026-12-01은 화요일(ISO 2)이다.
private let tuesday = day(2026, 12, 1)

private func routine(
  id: UUID = routineId, weekdays: [Int] = Array(1...7), startDate: CalendarDate = tuesday,
  sortOrder: Int = 0, isActive: Bool = true, createdAt: Date = stamp, deletedAt: Date? = nil
) -> Routine {
  Routine(
    id: id, title: "루틴", memo: nil, categoryId: nil, weekdays: weekdays, startDate: startDate,
    sortOrder: sortOrder, isActive: isActive, createdAt: createdAt, updatedAt: stamp, deletedAt: deletedAt)
}

/// "한다"로 만들어진 할 일. id는 후보 날짜로 만들고, `date`는 미루기를 흉내 내려고 따로 줄 수 있다.
private func acceptedTodo(
  routineId: UUID = routineId, candidateDate: CalendarDate, date: CalendarDate? = nil,
  linkedRoutineId: UUID?? = nil, deletedAt: Date? = nil
) -> Todo {
  Todo(
    id: DeterministicID.routineTodo(routineId: routineId, date: candidateDate),
    date: date ?? candidateDate, title: "루틴", memo: nil, categoryId: nil, isDone: false, doneAt: nil,
    sortOrder: 0, routineId: linkedRoutineId ?? routineId, createdAt: stamp, updatedAt: stamp,
    deletedAt: deletedAt)
}

private func skip(routineId: UUID = routineId, date: CalendarDate, deletedAt: Date? = nil) -> RoutineSkip {
  RoutineSkip(
    id: DeterministicID.routineSkip(routineId: routineId, date: date), routineId: routineId, date: date,
    createdAt: stamp, updatedAt: stamp, deletedAt: deletedAt)
}

private func ids(_ routines: [Routine]) -> [UUID] { routines.map(\.id) }

@Suite struct RoutineRulesTests {
  @Test func showsOnMatchingWeekdayFromStartDate() {
    let target = routine(weekdays: [2])  // 화요일만
    // 시작일 당일과 이후의 같은 요일
    #expect(ids(RoutineRules.candidates(on: tuesday, routines: [target], todos: [], skips: [])) == [routineId])
    #expect(ids(RoutineRules.candidates(on: day(2026, 12, 8), routines: [target], todos: [], skips: [])) == [routineId])
  }

  @Test func hiddenBeforeStartDate() {
    let target = routine()  // 매일, 시작일 12-01
    #expect(RoutineRules.candidates(on: day(2026, 11, 30), routines: [target], todos: [], skips: []).isEmpty)
    #expect(RoutineRules.candidates(on: day(2025, 12, 1), routines: [target], todos: [], skips: []).isEmpty)
  }

  @Test func hiddenOnNonMatchingWeekday() {
    let target = routine(weekdays: [2])
    #expect(RoutineRules.candidates(on: day(2026, 12, 2), routines: [target], todos: [], skips: []).isEmpty)  // 수
    #expect(RoutineRules.candidates(on: day(2026, 12, 7), routines: [target], todos: [], skips: []).isEmpty)  // 월
    // 요일이 비어 있으면 어느 날에도 나오지 않는다
    #expect(RoutineRules.candidates(on: tuesday, routines: [routine(weekdays: [])], todos: [], skips: []).isEmpty)
  }

  @Test func showsOnFutureDate() {
    // 오늘 개념이 없다. 먼 미래도 시작일 이후의 해당 요일이면 미리 결정할 수 있다.
    let target = routine()
    #expect(ids(RoutineRules.candidates(on: day(2030, 6, 15), routines: [target], todos: [], skips: [])) == [routineId])
  }

  @Test func staysOnPastUndecidedDate() {
    // 결정하지 않고 지난 날짜에도 후보가 그대로 남는다(자동으로 할 일이 되지 않는다).
    let target = routine(startDate: day(2026, 1, 5))  // 월요일
    let past = day(2026, 3, 2)
    #expect(ids(RoutineRules.candidates(on: past, routines: [target], todos: [], skips: [])) == [routineId])
  }

  @Test func hiddenWhenInactive() {
    let target = routine(isActive: false)
    #expect(RoutineRules.candidates(on: tuesday, routines: [target], todos: [], skips: []).isEmpty)
    #expect(RoutineRules.candidates(on: day(2030, 6, 15), routines: [target], todos: [], skips: []).isEmpty)
  }

  @Test func hiddenWhenRoutineDeleted() {
    let target = routine(deletedAt: stamp)
    #expect(RoutineRules.candidates(on: tuesday, routines: [target], todos: [], skips: []).isEmpty)
  }

  @Test func hiddenAfterAccept() {
    let accepted = acceptedTodo(candidateDate: tuesday)
    #expect(RoutineRules.candidates(on: tuesday, routines: [routine()], todos: [accepted], skips: []).isEmpty)
  }

  @Test func hiddenAfterAcceptedTodoDeleted() {
    // 할 일을 지워도 이미 결정한 것으로 본다(삭제 표시된 레코드도 존재로 센다).
    let deleted = acceptedTodo(candidateDate: tuesday, deletedAt: stamp)
    #expect(RoutineRules.candidates(on: tuesday, routines: [routine()], todos: [deleted], skips: []).isEmpty)
  }

  @Test func hiddenAfterAcceptedTodoPostponed() {
    // 12-01 후보를 12-05로 미뤘다. date가 달라도 id로 판정하니 12-01에는 돌아오지 않는다.
    let postponed = acceptedTodo(candidateDate: tuesday, date: day(2026, 12, 5))
    let target = routine()
    #expect(RoutineRules.candidates(on: tuesday, routines: [target], todos: [postponed], skips: []).isEmpty)
    // 12-05의 후보는 별개의 결정(id가 다르다)이라 그대로 남는다.
    #expect(
      ids(RoutineRules.candidates(on: day(2026, 12, 5), routines: [target], todos: [postponed], skips: []))
        == [routineId])
  }

  @Test func decidesByDeterministicIDNotByOtherFields() {
    // routineId 필드가 비어 있어도 결정적 id가 같으면 결정된 것이다.
    let unlinked = acceptedTodo(candidateDate: tuesday, linkedRoutineId: .some(nil))
    #expect(unlinked.routineId == nil)
    #expect(RoutineRules.candidates(on: tuesday, routines: [routine()], todos: [unlinked], skips: []).isEmpty)
  }

  @Test func hiddenAfterSkip() {
    #expect(RoutineRules.candidates(on: tuesday, routines: [routine()], todos: [], skips: [skip(date: tuesday)]).isEmpty)
  }

  @Test func skipOnOneDayDoesNotAffectNext() {
    let target = routine()
    let skips = [skip(date: tuesday)]
    #expect(RoutineRules.candidates(on: tuesday, routines: [target], todos: [], skips: skips).isEmpty)
    #expect(ids(RoutineRules.candidates(on: day(2026, 12, 2), routines: [target], todos: [], skips: skips)) == [routineId])
  }

  @Test func deletedSkipStillHides() {
    // 건너뛰기를 지워도 후보로 돌아가지 않는다(삭제는 항상 이긴다).
    let deleted = skip(date: tuesday, deletedAt: stamp)
    #expect(RoutineRules.candidates(on: tuesday, routines: [routine()], todos: [], skips: [deleted]).isEmpty)
  }

  @Test func decisionOfOneRoutineDoesNotHideAnother() {
    let otherId = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
    let first = routine()
    let second = routine(id: otherId)
    let todos = [acceptedTodo(routineId: routineId, candidateDate: tuesday)]
    let skips = [skip(routineId: routineId, date: day(2026, 12, 2))]
    #expect(ids(RoutineRules.candidates(on: tuesday, routines: [first, second], todos: todos, skips: skips)) == [otherId])
    #expect(ids(RoutineRules.candidates(on: day(2026, 12, 2), routines: [first, second], todos: todos, skips: skips)) == [otherId])
  }

  @Test func candidatesAreOrderedBySortOrderThenCreatedAtThenID() {
    let idA = UUID(uuidString: "00000000-0000-4000-8000-00000000000a")!
    let idB = UUID(uuidString: "00000000-0000-4000-8000-00000000000b")!
    let idC = UUID(uuidString: "00000000-0000-4000-8000-00000000000c")!
    let idD = UUID(uuidString: "00000000-0000-4000-8000-00000000000d")!
    let early = Date(timeIntervalSince1970: 10)
    let late = Date(timeIntervalSince1970: 20)
    let routines = [
      routine(id: idD, sortOrder: 2),
      routine(id: idB, sortOrder: 1, createdAt: late),
      routine(id: idC, sortOrder: 1, createdAt: early),
      routine(id: idA, sortOrder: 1, createdAt: early),
    ]
    let result = RoutineRules.candidates(on: tuesday, routines: routines, todos: [], skips: [])
    #expect(ids(result) == [idA, idC, idB, idD])
  }
}
