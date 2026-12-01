import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 위젯 확장의 순수 계산(`TodayEntry.swift`, 이 테스트 타깃이 같은 파일을 함께 컴파일한다).
/// 위젯 화면과 저장소 열기(`TodayWidget.swift`)는 WidgetKit과 앱 그룹이 필요해 여기서 테스트하지 않는다.
@Suite struct TodayWidgetLogicTests {
  private let today = CalendarDate(year: 2026, month: 12, day: 1)

  private func rows(_ count: Int) -> [TodayEntry.Row] {
    (0..<count).map { TodayEntry.Row(id: UUID(), title: "할 일 \($0)", isDone: false, colorHex: nil) }
  }

  // MARK: - 보일 줄과 "외 n개"

  @Test func showsEverythingWhenItFits() {
    let all = rows(4)
    let layout = TodayLayout(rows: all, capacity: 4)

    #expect(layout.visible == all)
    #expect(layout.hiddenCount == 0)
  }

  @Test func givesTheLastLineToTheOverflowCount() {
    let all = rows(7)
    let layout = TodayLayout(rows: all, capacity: 4)

    #expect(layout.visible == Array(all.prefix(3)), "마지막 한 줄은 '외 n개'가 쓴다")
    #expect(layout.hiddenCount == 4)
  }

  @Test func oneOverCapacityHidesTwo() {
    // 4줄 중 마지막 줄을 내주면 3개만 보이므로 5개일 때 못 보이는 것은 2개다(1개가 아니다).
    let layout = TodayLayout(rows: rows(5), capacity: 4)

    #expect(layout.visible.count == 3)
    #expect(layout.hiddenCount == 2)
  }

  @Test func emptyRowsShowNothing() {
    let layout = TodayLayout(rows: [], capacity: 4)

    #expect(layout.visible.isEmpty)
    #expect(layout.hiddenCount == 0)
  }

  @Test func tinyCapacityShowsOnlyTheCount() {
    let one = TodayLayout(rows: rows(3), capacity: 1)
    #expect(one.visible.isEmpty)
    #expect(one.hiddenCount == 3)

    let none = TodayLayout(rows: rows(3), capacity: 0)
    #expect(none.visible.isEmpty)
    #expect(none.hiddenCount == 3)
  }

  // MARK: - 오늘 목록

  @MainActor
  @Test func unfinishedComeFirstThenFinishedEachInSnapshotOrder() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let first = try await service.addTodo(title: "첫째", date: today, categoryId: nil)
    let second = try await service.addTodo(title: "둘째", date: today, categoryId: nil)
    let third = try await service.addTodo(title: "셋째", date: today, categoryId: nil)
    try await service.toggleDone(first.id)

    let result = TodayEntry.Row.rows(from: try await service.day(today))

    #expect(result.map(\.title) == ["둘째", "셋째", "첫째"])
    #expect(result.map(\.id) == [second.id, third.id, first.id])
    #expect(result.map(\.isDone) == [false, false, true])
  }

  @MainActor
  @Test func leavesOutOtherDaysDeletedTodosAndRoutineCandidates() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    _ = try await service.addTodo(title: "오늘", date: today, categoryId: nil)
    _ = try await service.addTodo(title: "내일", date: today.adding(days: 1), categoryId: nil)
    let deleted = try await service.addTodo(title: "지운 일", date: today, categoryId: nil)
    try await service.delete(todo: deleted.id)
    let stamp = Date(timeIntervalSince1970: 1_700_000_000)
    try await service.save(
      routine: Routine(
        id: UUID(), title: "스트레칭", memo: nil, categoryId: nil, weekdays: [1, 2, 3, 4, 5, 6, 7],
        startDate: today, sortOrder: 0, isActive: true, createdAt: stamp, updatedAt: stamp))

    let result = TodayEntry.Row.rows(from: try await service.day(today))

    #expect(result.map(\.title) == ["오늘"], "루틴 후보는 할 일이 아니라서 위젯에 나오지 않는다")
  }

  @MainActor
  @Test func rowsCarryTheirCategoryColorAndUncategorizedIsNil() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let stamp = Date(timeIntervalSince1970: 1_700_000_000)
    let study = TodoCategory(
      id: UUID(), name: "공부", color: "#56CCF2", sortOrder: 0, createdAt: stamp, updatedAt: stamp)
    try await service.save(category: study)
    let studied = try await service.addTodo(title: "공부 할 일", date: today, categoryId: study.id)
    _ = try await service.addTodo(title: "미분류 할 일", date: today, categoryId: nil)
    try await service.toggleDone(studied.id)

    let result = TodayEntry.Row.rows(from: try await service.day(today))

    // 끝낸 것은 뒤로 가도 자기 카테고리 색을 그대로 달고 있다.
    #expect(result.map(\.title) == ["미분류 할 일", "공부 할 일"])
    #expect(result.map(\.colorHex) == [nil, "#56CCF2"])
  }

  @MainActor
  @Test func togglingFlipsTheRowAndMovesItBehindTheUnfinished() async throws {
    // 위젯 체크 버튼이 하는 일: 같은 저장소에 toggleDone을 부르고 다시 읽는다.
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let one = try await service.addTodo(title: "하나", date: today, categoryId: nil)
    _ = try await service.addTodo(title: "둘", date: today, categoryId: nil)

    try await service.toggleDone(one.id)
    #expect(TodayEntry.Row.rows(from: try await service.day(today)).map(\.title) == ["둘", "하나"])

    try await service.toggleDone(one.id)
    #expect(TodayEntry.Row.rows(from: try await service.day(today)).map(\.title) == ["하나", "둘"])
  }

  // MARK: - 다음 자정

  private func calendar(_ identifier: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: identifier)!
    return calendar
  }

  private func date(
    _ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0
  ) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
  }

  @Test func nextMidnightIsTheStartOfTheFollowingDay() {
    let seoul = calendar("Asia/Seoul")

    #expect(
      TodayTimeline.nextMidnight(after: date(seoul, 2026, 12, 1, 14, 30), calendar: seoul)
        == date(seoul, 2026, 12, 2))
    #expect(
      TodayTimeline.nextMidnight(after: date(seoul, 2026, 12, 31, 23, 59), calendar: seoul)
        == date(seoul, 2027, 1, 1))
  }

  @Test func nextMidnightAfterExactlyMidnightIsTheNextOne() {
    let seoul = calendar("Asia/Seoul")

    #expect(
      TodayTimeline.nextMidnight(after: date(seoul, 2026, 12, 1), calendar: seoul) == date(seoul, 2026, 12, 2))
  }

  @Test func nextMidnightFollowsTheCalendarsTimeZoneAcrossDaylightSaving() {
    // 미국 서머타임이 끝나는 날(25시간)과 시작하는 날(23시간)에도 자정에 맞는다.
    let newYork = calendar("America/New_York")

    #expect(
      TodayTimeline.nextMidnight(after: date(newYork, 2026, 11, 1, 12), calendar: newYork)
        == date(newYork, 2026, 11, 2))
    #expect(
      TodayTimeline.nextMidnight(after: date(newYork, 2026, 3, 8, 12), calendar: newYork)
        == date(newYork, 2026, 3, 9))
  }

  // MARK: - 타임라인 항목

  @Test func timelineHoldsTodayNowAndTomorrowAtNextMidnight() {
    let seoul = calendar("Asia/Seoul")
    let now = date(seoul, 2026, 12, 1, 14, 30)
    let todayRows = [TodayEntry.Row(id: UUID(), title: "오늘 일", isDone: false, colorHex: nil)]
    let tomorrowRows = [TodayEntry.Row(id: UUID(), title: "내일 일", isDone: true, colorHex: "#56CCF2")]

    let entries = TodayTimeline.entries(
      now: now, today: .todos(todayRows), tomorrow: .todos(tomorrowRows), calendar: seoul)

    #expect(entries == [
      TodayEntry(date: now, content: .todos(todayRows)),
      TodayEntry(date: date(seoul, 2026, 12, 2), content: .todos(tomorrowRows)),
    ])
  }

  @Test func timelineEntriesCarryTheStoreUnavailableState() {
    let seoul = calendar("Asia/Seoul")
    let now = date(seoul, 2026, 12, 1, 9)

    let entries = TodayTimeline.entries(
      now: now, today: .storeUnavailable, tomorrow: .storeUnavailable, calendar: seoul)

    #expect(entries.map(\.content) == [.storeUnavailable, .storeUnavailable])
  }

  @Test func reloadComesAfterTheMidnightEntry() {
    let seoul = calendar("Asia/Seoul")
    let now = date(seoul, 2026, 12, 31, 23, 59)

    let entries = TodayTimeline.entries(now: now, today: .todos([]), tomorrow: .todos([]), calendar: seoul)
    let reload = TodayTimeline.reloadDate(after: now, calendar: seoul)

    #expect(entries[1].date == date(seoul, 2027, 1, 1))
    #expect(reload == date(seoul, 2027, 1, 2), "항목 둘이 다 지난 그다음 자정에 새로 받는다")
    #expect(entries.allSatisfy { $0.date < reload })
  }

  @Test func reloadDateFollowsTheCalendarsTimeZoneAcrossDaylightSaving() {
    let newYork = calendar("America/New_York")

    #expect(
      TodayTimeline.reloadDate(after: date(newYork, 2026, 11, 1, 12), calendar: newYork)
        == date(newYork, 2026, 11, 3))
    #expect(
      TodayTimeline.reloadDate(after: date(newYork, 2026, 3, 7, 12), calendar: newYork)
        == date(newYork, 2026, 3, 9))
  }

  @Test func timelineDaysAreTodayAndTheNextCalendarDay() {
    let seoul = calendar("Asia/Seoul")

    let days = TodayTimeline.days(now: date(seoul, 2026, 12, 1, 22), calendar: seoul)
    #expect(days.today == CalendarDate(year: 2026, month: 12, day: 1))
    #expect(days.tomorrow == CalendarDate(year: 2026, month: 12, day: 2))

    let yearEnd = TodayTimeline.days(now: date(seoul, 2026, 12, 31, 23, 59), calendar: seoul)
    #expect(yearEnd.today == CalendarDate(year: 2026, month: 12, day: 31))
    #expect(yearEnd.tomorrow == CalendarDate(year: 2027, month: 1, day: 1))
  }

  @MainActor
  @Test func tomorrowEntryShowsTomorrowsTodosNotYesterdaysList() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    _ = try await service.addTodo(title: "오늘 일", date: today, categoryId: nil)
    _ = try await service.addTodo(title: "내일 일", date: today.adding(days: 1), categoryId: nil)
    let seoul = calendar("Asia/Seoul")
    let now = date(seoul, 2026, 12, 1, 22)
    let days = TodayTimeline.days(now: now, calendar: seoul)

    let entries = TodayTimeline.entries(
      now: now,
      today: .todos(TodayEntry.Row.rows(from: try await service.day(days.today))),
      tomorrow: .todos(TodayEntry.Row.rows(from: try await service.day(days.tomorrow))),
      calendar: seoul)

    func titles(_ entry: TodayEntry) -> [String] {
      guard case .todos(let rows) = entry.content else { return [] }
      return rows.map(\.title)
    }
    #expect(titles(entries[0]) == ["오늘 일"])
    #expect(titles(entries[1]) == ["내일 일"])
  }

  // MARK: - 체크 버튼의 목표 상태

  private func stored(_ id: UUID, isDone: Bool, deleted: Bool = false) -> Todo {
    let stamp = Date(timeIntervalSince1970: 1_700_000_000)
    return Todo(
      id: id, date: today, title: "할 일", memo: nil, categoryId: nil, isDone: isDone,
      doneAt: isDone ? stamp : nil, sortOrder: 1, routineId: nil, createdAt: stamp, updatedAt: stamp,
      deletedAt: deleted ? stamp : nil)
  }

  @Test func togglesOnlyWhenStoredStateDiffersFromTarget() {
    let id = UUID()
    let open = [stored(id, isDone: false)]
    let done = [stored(id, isDone: true)]

    #expect(TodoToggle.shouldToggle(id, to: true, in: open))
    #expect(!TodoToggle.shouldToggle(id, to: false, in: open), "이미 안 한 상태면 쓰지 않는다")
    #expect(TodoToggle.shouldToggle(id, to: false, in: done))
    #expect(!TodoToggle.shouldToggle(id, to: true, in: done), "이미 한 상태면 쓰지 않는다")
  }

  @Test func doesNotToggleMissingOrDeletedTodos() {
    let id = UUID()

    #expect(!TodoToggle.shouldToggle(id, to: true, in: []))
    #expect(!TodoToggle.shouldToggle(id, to: true, in: [stored(UUID(), isDone: false)]))
    #expect(!TodoToggle.shouldToggle(id, to: true, in: [stored(id, isDone: false, deleted: true)]))
  }

  @MainActor
  @Test func pressingTheSameButtonTwiceChecksOnlyOnce() async throws {
    // 위젯 인텐트가 하는 일: 읽고, 목표와 다를 때만 toggleDone. 같은 버튼(목표 true)을 두 번 눌러도 완료로 남는다.
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let todo = try await service.addTodo(title: "하나", date: today, categoryId: nil)

    func press(to target: Bool) async throws {
      if TodoToggle.shouldToggle(todo.id, to: target, in: try await environment.store.fetchAll().todos) {
        try await service.toggleDone(todo.id)
      }
    }
    func isDone() async throws -> Bool? {
      try await environment.store.fetchAll().todos.first { $0.id == todo.id }?.isDone
    }

    try await press(to: true)
    let afterFirst = try await environment.store.fetchAll().todos.first { $0.id == todo.id }
    try await press(to: true)  // 화면이 낡아 같은 버튼이 한 번 더 눌렸다
    let afterSecond = try await environment.store.fetchAll().todos.first { $0.id == todo.id }

    #expect(afterFirst?.isDone == true)
    #expect(afterSecond?.isDone == true)
    #expect(afterSecond == afterFirst, "두 번째 누름은 아무것도 쓰지 않는다(updatedAt도 그대로)")

    try await press(to: false)
    #expect(try await isDone() == false)
  }
}
