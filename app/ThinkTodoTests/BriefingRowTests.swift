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

  @Test func summaryLineJoinsCountsToTheirUnits() {
    let joined = BriefingSummaryLine.keepingCountsTogether("오늘 11개 남았고, 밀린 일이 1개 있어요.")
    #expect(joined == "오늘 11\u{2060}개 남았고, 밀린 일이 1\u{2060}개 있어요.")
    #expect(BriefingSummaryLine.keepingCountsTogether("오늘 잡힌 일이 없어요. +로 추가해 보세요.") == "오늘 잡힌 일이 없어요. +로 추가해 보세요.")
  }

  @Test func summaryLineEmphasizesOnlyCountsWithTheirUnits() {
    typealias Segment = BriefingSummaryLine.Segment
    #expect(
      BriefingSummaryLine.segments("오늘 11개 남았고, 밀린 일이 1개 있어요.") == [
        Segment(text: "오늘 ", isCount: false),
        Segment(text: "11\u{2060}개", isCount: true),
        Segment(text: " 남았고, 밀린 일이 ", isCount: false),
        Segment(text: "1\u{2060}개", isCount: true),
        Segment(text: " 있어요.", isCount: false),
      ])
    #expect(
      BriefingSummaryLine.segments("오늘 잡힌 일이 없어요. +로 추가해 보세요.") == [
        Segment(text: "오늘 잡힌 일이 없어요. +로 추가해 보세요.", isCount: false)
      ])
  }

  @Test func singleDigitMonthAndDayAreNotPadded() {
    let detail = BriefingRowDetail(date: CalendarDate(year: 2026, month: 1, day: 5), categoryName: nil)
    #expect(detail.text == "1/5")
    #expect(detail.accessibilityText == "1월 5일")
  }
}
