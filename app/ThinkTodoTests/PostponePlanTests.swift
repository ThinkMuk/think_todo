import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct PostponePlanTests {
  private let today = CalendarDate(year: 2026, month: 12, day: 1)

  @Test func pastTodoGoesToToday() {
    let plan = PostponePlan.make(todoDate: CalendarDate(year: 2026, month: 11, day: 29), today: today)
    #expect(
      plan.quick == [
        .init(action: .postponeToday, date: today),
        .init(action: .postponeTomorrow, date: today.adding(days: 1)),
      ])
    #expect(plan.pickerDefault == today.adding(days: 1))
  }

  @Test func todayTodoGoesToNextDay() {
    let plan = PostponePlan.make(todoDate: today, today: today)
    #expect(plan.quick == [.init(action: .postponeTomorrow, date: today.adding(days: 1))])
    #expect(plan.pickerDefault == today.adding(days: 1))
  }

  @Test func futureTodoGoesToItsNextDay() {
    let future = CalendarDate(year: 2026, month: 12, day: 5)
    let plan = PostponePlan.make(todoDate: future, today: today)
    #expect(plan.quick[0].date == CalendarDate(year: 2026, month: 12, day: 6))
    #expect(plan.quick.count == 1)
    #expect(plan.pickerDefault == CalendarDate(year: 2026, month: 12, day: 6))
  }

  // MARK: 빠른 선택(shortcuts)

  /// 2026-12-01은 화요일이다. 12/4 금, 12/5 토, 12/6 일, 12/7 월.
  private func date(_ month: Int, _ day: Int, year: Int = 2026) -> CalendarDate {
    CalendarDate(year: year, month: month, day: day)
  }

  private func shortcuts(todo: CalendarDate, today: CalendarDate) -> [PostponePlan.Shortcut] {
    PostponePlan.make(todoDate: todo, today: today).shortcuts
  }

  @Test func shortcutsForTodayTodoUseTodayNames() {
    // 오늘(화)의 할 일: 기준일 = 오늘.
    #expect(
      shortcuts(todo: today, today: today) == [
        .init(title: "내일", date: date(12, 2), caption: "12/2 수"),
        .init(title: "모레", date: date(12, 3), caption: "12/3 목"),
        .init(title: "다음 주 월요일", date: date(12, 7), caption: "12/7 월"),
      ])
  }

  @Test func shortcutsForPastTodoAreBasedOnToday() {
    // 지난 날의 할 일은 오늘이 기준일이라 이름도 "오늘일 때" 쪽이다.
    #expect(shortcuts(todo: date(11, 20), today: today) == shortcuts(todo: today, today: today))
  }

  @Test func shortcutsForFutureTodoAreBasedOnItsDate() {
    // 앞날(토 12/5)의 할 일: 기준일 = 12/5. 토요일이라 첫 월요일(12/7)이 2번과 겹쳐 그 다음 주 월요일(12/14)로 민다.
    #expect(
      shortcuts(todo: date(12, 5), today: today) == [
        .init(title: "다음 날", date: date(12, 6), caption: "12/6 일"),
        .init(title: "이틀 뒤", date: date(12, 7), caption: "12/7 월"),
        .init(title: "다음 월요일", date: date(12, 14), caption: "12/14 월"),
      ])
  }

  @Test func shortcutsWhenBaseIsFriday() {
    // 금 12/4: 첫 월요일 12/7이 +3이라 1·2번(+1, +2)과 겹치지 않는다.
    #expect(
      shortcuts(todo: date(12, 4), today: today).map(\.date) == [date(12, 5), date(12, 6), date(12, 7)])
  }

  @Test func shortcutsWhenBaseIsSaturday() {
    // 토 12/5: 첫 월요일 12/7(+2)이 2번과 겹쳐 12/14로 민다.
    #expect(
      shortcuts(todo: date(12, 5), today: today).map(\.date) == [date(12, 6), date(12, 7), date(12, 14)])
  }

  @Test func shortcutsWhenBaseIsSunday() {
    // 일 12/6: 첫 월요일 12/7(+1)이 1번과 겹쳐 12/14로 민다.
    #expect(
      shortcuts(todo: date(12, 6), today: today).map(\.date) == [date(12, 7), date(12, 8), date(12, 14)])
  }

  @Test func shortcutsWhenBaseIsMonday() {
    // 월 12/7: 기준일이 월요일이면 7일 뒤(12/14).
    #expect(
      shortcuts(todo: date(12, 7), today: today).map(\.date) == [date(12, 8), date(12, 9), date(12, 14)])
  }

  @Test func shortcutsWhenTodayIsWeekendUseTodayNames() {
    // 오늘이 토요일(12/5)이고 할 일이 오늘 것이면 기준일 = 오늘이라 오늘 쪽 이름이다.
    let saturday = date(12, 5)
    let result = shortcuts(todo: saturday, today: saturday)
    #expect(result.map(\.title) == ["내일", "모레", "다음 주 월요일"])
    #expect(result.map(\.date) == [date(12, 6), date(12, 7), date(12, 14)])
  }

  @Test func shortcutsCrossMonthAndYearBoundaries() {
    // 2026-12-31(목): 내일은 해를 넘긴다. 글자는 월·일에 0을 채우지 않는다.
    let result = shortcuts(todo: date(12, 31), today: date(12, 31))
    #expect(result.map(\.caption) == ["1/1 금", "1/2 토", "1/4 월"])
    #expect(result.map(\.date) == [date(1, 1, year: 2027), date(1, 2, year: 2027), date(1, 4, year: 2027)])
  }

  @Test func shortcutsAreAlwaysDistinctAfterBaseAndNeverTheOriginalDate() {
    // 기준일이 월~일 어느 요일이든, 오늘이 그 앞이든 같든 뒤든 셋은 서로 다르고 기준일·원래 날짜보다 뒤다.
    for todayOffset in 0..<7 {
      let currentDay = today.adding(days: todayOffset)
      for todoOffset in -10..<14 {
        let todo = currentDay.adding(days: todoOffset)
        let result = shortcuts(todo: todo, today: currentDay)
        let base = max(currentDay, todo)
        #expect(result.count == 3)
        #expect(Set(result.map(\.date)).count == 3)
        #expect(result.allSatisfy { $0.date > base && $0.date != todo })
        #expect(result.map(\.date) == result.map(\.date).sorted())
      }
    }
  }

  @Test func quickAndPickerDefaultAreUnchangedByShortcuts() {
    // 빠른 미루기 아이콘과 처음 고를 날은 빠른 선택을 더해도 그대로다.
    let plan = PostponePlan.make(todoDate: date(12, 5), today: today)
    #expect(plan.quick == [.init(action: .postponeTomorrow, date: date(12, 6))])
    #expect(plan.pickerDefault == date(12, 6))
  }
}
