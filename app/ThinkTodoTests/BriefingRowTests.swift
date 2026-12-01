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

  @Test func summaryLineMarksCountsByWhatTheyCount() {
    typealias Segment = BriefingSummaryLine.Segment
    #expect(
      BriefingSummaryLine.segments("오늘 11개 남았고, 밀린 일이 1개 있어요.") == [
        Segment(text: "오늘 ", kind: .plain),
        Segment(text: "11\u{2060}개", kind: .remaining),
        Segment(text: " 남았고, 밀린 일이 ", kind: .plain),
        Segment(text: "1\u{2060}개", kind: .overdue),
        Segment(text: " 있어요.", kind: .plain),
      ])
    #expect(
      BriefingSummaryLine.segments("오늘 할 일은 다 끝냈어요. 밀린 일이 2개 있어요.").map(\.kind) == [.plain, .overdue, .plain])
    #expect(
      BriefingSummaryLine.segments("오늘 잡힌 일은 없어요. 루틴 후보가 3개 있어요.").map(\.kind) == [.plain, .candidate, .plain])
    #expect(
      BriefingSummaryLine.segments("오늘 잡힌 일이 없어요. +로 추가해 보세요.") == [
        Segment(text: "오늘 잡힌 일이 없어요. +로 추가해 보세요.", kind: .plain)
      ])
  }

  /// 요약 줄은 숫자 앞의 글로 색을 고른다. 브리핑이 만드는 문장이 그 글을 그대로 쓰는지 본다.
  @Test func summaryLineReadsTheSentencesTheBriefingWrites() {
    let both = TodayBriefing.message(remaining: 4, total: 6, overdue: 2, candidates: 0)
    #expect(BriefingSummaryLine.segments(both).map(\.kind) == [.plain, .remaining, .plain, .overdue, .plain])
    let candidates = TodayBriefing.message(remaining: 0, total: 0, overdue: 0, candidates: 3)
    #expect(BriefingSummaryLine.segments(candidates).map(\.kind) == [.plain, .candidate, .plain])
  }

  @Test func singleDigitMonthAndDayAreNotPadded() {
    let detail = BriefingRowDetail(date: CalendarDate(year: 2026, month: 1, day: 5), categoryName: nil)
    #expect(detail.text == "1/5")
    #expect(detail.accessibilityText == "1월 5일")
  }
}
