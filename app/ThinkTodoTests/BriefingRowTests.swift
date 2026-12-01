import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct BriefingRowTests {
  @Test(
    arguments: [
      (CalendarDate?.some(CalendarDate(year: 2026, month: 11, day: 29)), String?.some("Dev"), "11/29 · Dev", "11월 29일, Dev"),
      (CalendarDate?.some(CalendarDate(year: 2026, month: 11, day: 29)), String?.none, "11/29", "11월 29일"),
      (CalendarDate?.none, String?.some("Dev"), "Dev", "Dev"),
      (CalendarDate?.none, String?.none, "", ""),
    ])
  func detailText(date: CalendarDate?, categoryName: String?, text: String, accessibilityText: String) {
    let detail = BriefingRowDetail(date: date, categoryName: categoryName)
    #expect(detail.text == text)
    #expect(detail.accessibilityText == accessibilityText)
  }

  @Test func singleDigitMonthAndDayAreNotPadded() {
    let detail = BriefingRowDetail(date: CalendarDate(year: 2026, month: 1, day: 5), categoryName: nil)
    #expect(detail.text == "1/5")
    #expect(detail.accessibilityText == "1월 5일")
  }
}
