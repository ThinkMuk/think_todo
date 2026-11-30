import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 위젯 확장의 순수 계산(`TodayEntry.swift`, 이 테스트 타깃이 같은 파일을 함께 컴파일한다).
/// 위젯 화면과 저장소 열기(`TodayWidget.swift`)는 WidgetKit과 앱 그룹이 필요해 여기서 테스트하지 않는다.
@Suite struct TodayWidgetLogicTests {
  private let today = CalendarDate(year: 2026, month: 12, day: 1)

  private func rows(_ count: Int) -> [TodayEntry.Row] {
    (0..<count).map { TodayEntry.Row(id: UUID(), title: "할 일 \($0)", isDone: false) }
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
}
