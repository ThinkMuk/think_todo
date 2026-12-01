import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 맥 보드 부품이 읽어 주는 글. 화면 없이 확인한다.
@Suite struct BoardComponentTextTests {
  @Test func fillingCircleValueFollowsTheThreeStates() {
    #expect(FillingCircle.valueText(done: 0, total: 0) == "할 일 없음")
    #expect(FillingCircle.valueText(done: 0, total: 7) == "7개 중 0개 완료")
    #expect(FillingCircle.valueText(done: 2, total: 7) == "7개 중 2개 완료")
    #expect(FillingCircle.valueText(done: 7, total: 7) == "7개 모두 완료")
    // 끝낸 수가 전체를 넘어도 모두 끝낸 것으로 읽는다.
    #expect(FillingCircle.valueText(done: 8, total: 7) == "7개 모두 완료")
  }

  @Test func weekDayCellNameIsTheKoreanDateWithWeekday() {
    #expect(WeekDayCell.accessibilityName(for: CalendarDate(year: 2026, month: 12, day: 1)) == "12월 1일 화요일")
    #expect(WeekDayCell.accessibilityName(for: CalendarDate(year: 2026, month: 11, day: 29)) == "11월 29일 일요일")
  }

  @Test func weekDayCellValueTellsProgressAndToday() {
    #expect(WeekDayCell.accessibilityValue(total: 7, done: 2, isToday: false) == "7개 중 2개 완료")
    #expect(WeekDayCell.accessibilityValue(total: 0, done: 0, isToday: false) == "할 일 없음")
    #expect(WeekDayCell.accessibilityValue(total: 7, done: 2, isToday: true) == "오늘, 7개 중 2개 완료")
    #expect(WeekDayCell.accessibilityValue(total: 0, done: 0, isToday: true) == "오늘, 할 일 없음")
  }
}
