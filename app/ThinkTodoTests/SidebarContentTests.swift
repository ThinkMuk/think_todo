import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 맥 사이드바가 보일 글과 링 값. 화면 없이 확인한다.
@Suite struct SidebarContentTests {
  private func date(_ month: Int, _ day: Int, year: Int = 2026) -> CalendarDate {
    CalendarDate(year: year, month: month, day: day)
  }

  // MARK: 큰 날짜 머리

  @Test func bigDayIsAlwaysTwoDigits() {
    #expect(SidebarContent.bigDay(date(12, 2)) == "02")
    #expect(SidebarContent.bigDay(date(12, 9)) == "09")
    #expect(SidebarContent.bigDay(date(12, 10)) == "10")
    #expect(SidebarContent.bigDay(date(12, 31)) == "31")
  }

  @Test func weekdayIsWrittenInFull() {
    #expect(SidebarContent.weekday(date(12, 1)) == "화요일")
    #expect(SidebarContent.weekday(date(12, 2)) == "수요일")
    #expect(SidebarContent.weekday(date(12, 6)) == "일요일")
  }

  @Test func yearMonthHasNoLeadingZeroOrDay() {
    #expect(SidebarContent.yearMonth(date(12, 2)) == "2026년 12월")
    #expect(SidebarContent.yearMonth(date(1, 5, year: 2027)) == "2027년 1월")
  }

  // MARK: 달력 칸 높이

  /// iOS는 칸 높이를 넘기지 않으므로 지금 값(54)이 그대로여야 하고, 사이드바가 넘긴 값(46)은 그대로 남는다.
  @MainActor @Test func monthViewKeepsItsCellHeightUnlessAsked() throws {
    let service = try AppEnvironment(mode: .test).service
    let model = MonthViewModel(service: service, year: 2026, month: 12)
    let today = date(12, 2)
    #expect(MonthView(model: model, selected: today, today: today, onSelect: { _ in }).cellHeight == 54)
    #expect(MonthView(model: model, selected: today, today: today, cellHeight: 46, onSelect: { _ in }).cellHeight == 46)
  }

  // MARK: 주 카테고리 상자의 제목

  @Test func titleIsThisWeekWhenTheShownWeekHoldsToday() {
    let today = date(12, 2)
    // 오늘이 든 주(일요일 시작): 11월 29일 ~ 12월 5일.
    let week = WeekRange.containing(today, start: .sunday)
    #expect(SidebarContent.categoriesTitle(weekDays: week, today: today) == "이번 주 카테고리")
    // 같은 주의 다른 날을 골라도 주는 그대로라 제목도 그대로다.
    #expect(SidebarContent.categoriesTitle(weekDays: WeekRange.containing(date(12, 5), start: .sunday), today: today) == "이번 주 카테고리")
  }

  @Test func titleNamesTheStartOfAnotherWeek() {
    let today = date(12, 2)
    let next = WeekRange.containing(date(12, 9), start: .sunday)
    #expect(SidebarContent.categoriesTitle(weekDays: next, today: today) == "12월 6일 주 카테고리")
    let previous = WeekRange.containing(date(11, 20), start: .sunday)
    #expect(SidebarContent.categoriesTitle(weekDays: previous, today: today) == "11월 15일 주 카테고리")
  }

  @Test func titleFollowsTheWeekStartSetting() {
    let today = date(12, 2)
    let monday = WeekRange.containing(date(12, 9), start: .monday)
    #expect(SidebarContent.categoriesTitle(weekDays: monday, today: today) == "12월 7일 주 카테고리")
  }

  @Test func titleFallsBackToThisWeekWhileTheWeekIsEmpty() {
    #expect(SidebarContent.categoriesTitle(weekDays: [], today: date(12, 2)) == "이번 주 카테고리")
  }

  // MARK: 진행 링의 값

  @Test func ringHasNoProgressWhenThereAreNoTodos() {
    let snapshot = BoardFixtures.snapshot(on: date(12, 2), categories: [], todos: [])
    #expect(SidebarContent.ringProgress(of: snapshot) == nil)
  }

  /// 끝낸 것만 카테고리 색 조각이 된다. 카테고리 순서를 따르고 미분류는 맨 뒤다.
  @Test func ringSegmentsFollowTheCategoryOrder() throws {
    let day = date(12, 2)
    let study = BoardFixtures.category("공부", sortOrder: 0, color: "#56CCF2")
    let move = BoardFixtures.category("운동", sortOrder: 1, color: "#6FCF97")
    let todos = [
      BoardFixtures.todo("가", on: day, categoryId: study.id, isDone: true),
      BoardFixtures.todo("나", on: day, categoryId: study.id, isDone: true),
      BoardFixtures.todo("다", on: day, categoryId: study.id),
      BoardFixtures.todo("라", on: day, categoryId: move.id),
      BoardFixtures.todo("마", on: day, categoryId: nil, isDone: true),
    ]
    let snapshot = BoardFixtures.snapshot(on: day, categories: [study, move], todos: todos)

    let progress = try #require(SidebarContent.ringProgress(of: snapshot))
    #expect(progress.total == 5)
    #expect(progress.done == 3)
    #expect(progress.segments == [.init(colorHex: "#56CCF2", done: 2), .init(colorHex: nil, done: 1)])
  }

  @Test func ringWithNothingDoneIsAnEmptyRingOfTheTotal() throws {
    let day = date(12, 2)
    let todos = [BoardFixtures.todo("가", on: day, categoryId: nil), BoardFixtures.todo("나", on: day, categoryId: nil)]
    let snapshot = BoardFixtures.snapshot(on: day, categories: [], todos: todos)
    let progress = try #require(SidebarContent.ringProgress(of: snapshot))
    #expect(progress.total == 2)
    #expect(progress.done == 0)
    #expect(progress.segments.isEmpty)
  }

  /// 달력 칸의 링과 같은 규칙이므로, 같은 날을 달에서 읽은 값과 같아야 한다.
  @MainActor @Test func ringMatchesTheMonthProgressOfTheSameDay() async throws {
    let service = try AppEnvironment(mode: .test).service
    let day = date(12, 2)
    let study = BoardFixtures.category("공부", sortOrder: 0, color: "#56CCF2")
    try await service.save(category: study)
    let first = try await service.addTodo(title: "가", date: day, categoryId: study.id)
    _ = try await service.addTodo(title: "나", date: day, categoryId: nil)
    let third = try await service.addTodo(title: "다", date: day, categoryId: nil)
    try await service.toggleDone(first.id)
    try await service.toggleDone(third.id)

    let snapshot = try await service.day(day)
    let month = try await service.monthProgress(year: 2026, month: 12)
    #expect(SidebarContent.ringProgress(of: snapshot) == month[day])
  }
}
