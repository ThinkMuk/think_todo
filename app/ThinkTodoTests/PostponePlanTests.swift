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
}
