import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 미루기 날짜 고르기의 판정과 이동 규칙(설계 6.4), 달 넘기기 하한(`earliestMonth`), 칸 접근성 이름.
@MainActor @Suite struct PostponeDateRulesTests {
  /// 오늘 = 2026-12-01(화), 원래 날짜 = 2026-12-10(목).
  private let rules = PostponeDateRules(today: day(2026, 12, 1), origin: day(2026, 12, 10))

  // MARK: 고를 수 있는 날

  @Test func daysBeforeTodayAreNotSelectable() {
    #expect(!rules.isSelectable(day(2026, 11, 30)))
    #expect(!rules.isSelectable(day(2025, 12, 2)))
  }

  @Test func todayIsSelectable() {
    #expect(rules.isSelectable(day(2026, 12, 1)))
  }

  @Test func originIsNotSelectable() {
    #expect(!rules.isSelectable(day(2026, 12, 10)))
  }

  @Test func daysAfterTodayAreSelectableOnBothSidesOfTheOrigin() {
    // 원래 날짜보다 앞이고 오늘 이후인 날도 된다(앞날의 할 일을 당기는 것).
    #expect(rules.isSelectable(day(2026, 12, 2)))
    #expect(rules.isSelectable(day(2026, 12, 9)))
    #expect(rules.isSelectable(day(2026, 12, 11)))
    #expect(rules.isSelectable(day(2027, 6, 1)))
  }

  @Test func overdueOriginIsNotSelectableAndTodayStaysSelectable() {
    // 원래 날짜가 오늘 이전(밀린 일)이어도 오늘은 고를 수 있다("오늘로").
    let overdue = PostponeDateRules(today: day(2026, 12, 1), origin: day(2026, 11, 20))
    #expect(!overdue.isSelectable(day(2026, 11, 20)))
    #expect(overdue.isSelectable(day(2026, 12, 1)))
  }

  @Test func dayOutsideContractRangeIsNotSelectable() {
    #expect(!rules.isSelectable(day(10_000, 1, 1)))
  }

  @Test func earliestMonthIsTheMonthOfToday() {
    #expect(rules.earliestMonth == day(2026, 12, 1))
  }

  // MARK: ← → ↑ ↓

  @Test func arrowsMoveByOneDayAndOneWeek() {
    let from = day(2026, 12, 12)
    #expect(rules.moved(from, .day(1)) == day(2026, 12, 13))
    #expect(rules.moved(from, .day(-1)) == day(2026, 12, 11))
    #expect(rules.moved(from, .week(1)) == day(2026, 12, 19))
    #expect(rules.moved(from, .week(-1)) == day(2026, 12, 5))
  }

  @Test func arrowsCrossMonthEnds() {
    #expect(rules.moved(day(2026, 12, 31), .day(1)) == day(2027, 1, 1))
    #expect(rules.moved(day(2027, 1, 1), .day(-1)) == day(2026, 12, 31))
    #expect(rules.moved(day(2026, 12, 29), .week(1)) == day(2027, 1, 5))
  }

  @Test func arrowsStopAtToday() {
    // 오늘 이전으로는 가지 않는다(멈춤).
    #expect(rules.moved(day(2026, 12, 1), .day(-1)) == day(2026, 12, 1))
    #expect(rules.moved(day(2026, 12, 5), .week(-1)) == day(2026, 12, 5))
    #expect(rules.moved(day(2026, 12, 8), .week(-1)) == day(2026, 12, 1))
  }

  @Test func arrowsSkipOverTheOriginInTheDirectionOfTravel() {
    // → 이면 다음 날, ← 이면 전날, ↑↓ 이면 한 주 더 간다.
    #expect(rules.moved(day(2026, 12, 9), .day(1)) == day(2026, 12, 11))
    #expect(rules.moved(day(2026, 12, 11), .day(-1)) == day(2026, 12, 9))
    #expect(rules.moved(day(2026, 12, 3), .week(1)) == day(2026, 12, 17))
    #expect(rules.moved(day(2026, 12, 17), .week(-1)) == day(2026, 12, 3))
  }

  @Test func skippingTheOriginStaysPutWhenTheNextCellIsBeforeToday() {
    // 원래 날짜 바로 앞이 오늘 이전이면 움직이지 않는다.
    let rules = PostponeDateRules(today: day(2026, 12, 5), origin: day(2026, 12, 10))
    #expect(rules.moved(day(2026, 12, 17), .week(-1)) == day(2026, 12, 17))
    let todayIsOrigin = PostponeDateRules(today: day(2026, 12, 1), origin: day(2026, 12, 1))
    #expect(todayIsOrigin.moved(day(2026, 12, 2), .day(-1)) == day(2026, 12, 2))
  }

  @Test func arrowsAcrossAnOverdueOriginAreNotAffected() {
    // 원래 날짜가 오늘 이전이면 화살표가 닿을 일이 없다.
    let overdue = PostponeDateRules(today: day(2026, 12, 1), origin: day(2026, 11, 20))
    #expect(overdue.moved(day(2026, 12, 2), .day(-1)) == day(2026, 12, 1))
    #expect(overdue.moved(day(2026, 12, 1), .day(-1)) == day(2026, 12, 1))
  }

  @Test func arrowsStopAtTheContractUpperBound() {
    let last = day(9999, 12, 31)
    let rules = PostponeDateRules(today: day(2026, 12, 1), origin: day(2026, 12, 10))
    #expect(rules.moved(last, .day(1)) == last)
    #expect(rules.moved(day(9999, 12, 30), .day(1)) == last)
    #expect(rules.moved(day(9999, 12, 28), .week(1)) == day(9999, 12, 28))
    #expect(rules.moved(last, .month(1)) == last)
  }

  // MARK: Page Up / Page Down / Home

  @Test func pageKeysMoveByOneMonthKeepingTheDay() {
    #expect(rules.moved(day(2026, 12, 15), .month(1)) == day(2027, 1, 15))
    #expect(rules.moved(day(2027, 1, 15), .month(-1)) == day(2026, 12, 15))
  }

  @Test func pageKeysClampToTheLastDayOfShortMonths() {
    #expect(rules.moved(day(2027, 1, 31), .month(1)) == day(2027, 2, 28))
    #expect(rules.moved(day(2028, 1, 31), .month(1)) == day(2028, 2, 29))
    #expect(rules.moved(day(2027, 3, 31), .month(-1)) == day(2027, 2, 28))
    #expect(rules.moved(day(2026, 12, 31), .month(1)) == day(2027, 1, 31))
  }

  @Test func pageUpDoesNotGoBeforeToday() {
    // 한 달 앞이 오늘 이전이면 움직이지 않는다.
    #expect(rules.moved(day(2026, 12, 15), .month(-1)) == day(2026, 12, 15))
    #expect(rules.moved(day(2026, 12, 1), .month(-1)) == day(2026, 12, 1))
  }

  @Test func pageKeysSkipOneDayPastTheOrigin() {
    // 설계는 화살표만 말한다. 달 이동이 원래 날짜에 닿으면 가던 방향으로 하루 더 간다.
    let rules = PostponeDateRules(today: day(2026, 12, 1), origin: day(2027, 1, 15))
    #expect(rules.moved(day(2026, 12, 15), .month(1)) == day(2027, 1, 16))
    #expect(rules.moved(day(2027, 2, 15), .month(-1)) == day(2027, 1, 14))
  }

  @Test func homeGoesToToday() {
    #expect(rules.moved(day(2027, 3, 3), .today) == day(2026, 12, 1))
    #expect(rules.moved(day(2026, 12, 1), .today) == day(2026, 12, 1))
  }

  @Test func homeGoesToTomorrowWhenTodayIsTheOrigin() {
    // 오늘이 원래 날짜면 오늘을 고를 수 없다. 오늘 다음 날로 간다.
    let todayIsOrigin = PostponeDateRules(today: day(2026, 12, 1), origin: day(2026, 12, 1))
    #expect(todayIsOrigin.moved(day(2027, 3, 3), .today) == day(2026, 12, 2))
  }

  @Test func movesFromSelectableDaysAlwaysEndOnSelectableDays() {
    let moves: [PostponeDateRules.Move] = [
      .day(1), .day(-1), .week(1), .week(-1), .month(1), .month(-1), .today,
    ]
    for origin in [day(2026, 11, 20), day(2026, 12, 1), day(2026, 12, 10), day(2027, 1, 31)] {
      let rules = PostponeDateRules(today: day(2026, 12, 1), origin: origin)
      for offset in 0..<120 {
        let from = day(2026, 12, 1).adding(days: offset)
        guard rules.isSelectable(from) else { continue }
        for move in moves {
          let result = rules.moved(from, move)
          #expect(rules.isSelectable(result), "origin \(origin.string) from \(from.string) \(move)")
        }
      }
    }
  }

  // MARK: 달 넘기기 하한(earliestMonth)

  @Test func previousMonthIsBlockedAtOrBeforeEarliestMonth() {
    let earliest = day(2026, 12, 1)
    #expect(!MonthView.canMoveToPreviousMonth(year: 2026, month: 12, earliestMonth: earliest))
    #expect(!MonthView.canMoveToPreviousMonth(year: 2026, month: 11, earliestMonth: earliest))
    #expect(!MonthView.canMoveToPreviousMonth(year: 2025, month: 12, earliestMonth: earliest))
  }

  @Test func previousMonthIsAllowedAfterEarliestMonth() {
    let earliest = day(2026, 12, 20)  // 달만 본다(날은 상관없다).
    #expect(MonthView.canMoveToPreviousMonth(year: 2027, month: 1, earliestMonth: earliest))
    #expect(MonthView.canMoveToPreviousMonth(year: 2027, month: 12, earliestMonth: earliest))
  }

  @Test func previousMonthIsAlwaysAllowedWithoutEarliestMonth() {
    #expect(MonthView.canMoveToPreviousMonth(year: 2026, month: 1, earliestMonth: nil))
  }

  // MARK: 칸 접근성 이름

  @Test func accessibilityNameForAPlainDayIsJustTheDate() {
    #expect(name("12월 3일") == "12월 3일")
  }

  @Test func accessibilityNameMentionsTodaySelectedOriginAndBlocked() {
    #expect(name("12월 2일", isToday: true) == "오늘, 12월 2일")
    #expect(name("12월 9일", isSelected: true) == "12월 9일, 고름")
    #expect(name("12월 2일", isToday: true, isSelected: true) == "오늘, 12월 2일, 고름")
    #expect(name("12월 5일", availability: .origin) == "원래 날짜, 12월 5일, 고를 수 없음")
    #expect(name("12월 1일", availability: .disabled) == "12월 1일, 고를 수 없음")
    // 원래 날짜가 오늘이면 원래 날짜 쪽을 말한다.
    #expect(name("12월 2일", isToday: true, availability: .origin) == "원래 날짜, 12월 2일, 고를 수 없음")
  }

  private func name(
    _ date: String, isToday: Bool = false, isSelected: Bool = false,
    availability: CalendarDayCell.Availability = .normal
  ) -> String {
    CalendarDayCell.dateOnlyAccessibilityName(
      dateText: date, isToday: isToday, availability: availability, isSelected: isSelected)
  }
}

private func day(_ year: Int, _ month: Int, _ day: Int) -> CalendarDate {
  CalendarDate(year: year, month: month, day: day)
}
