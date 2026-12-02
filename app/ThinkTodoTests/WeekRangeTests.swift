import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct WeekRangeTests {
  private let tuesday = CalendarDate(year: 2026, month: 12, day: 1)

  @Test func sundayStartContainsTheDateAndStartsOnSunday() {
    let days = WeekRange.containing(tuesday)
    #expect(days.count == 7)
    #expect(days.first == CalendarDate(year: 2026, month: 11, day: 29))
    #expect(days.last == CalendarDate(year: 2026, month: 12, day: 5))
    #expect(days.contains(tuesday))
  }

  @Test func mondayStartShiftsTheWeekByOneDay() {
    let days = WeekRange.containing(tuesday, start: .monday)
    #expect(days.first == CalendarDate(year: 2026, month: 11, day: 30))
    #expect(days.last == CalendarDate(year: 2026, month: 12, day: 6))
  }

  @Test func weekdayNamesFollowTheStartDay() {
    #expect(WeekRange.weekdayNames() == ["일", "월", "화", "수", "목", "금", "토"])
    #expect(WeekRange.weekdayNames(start: .sunday) == ["일", "월", "화", "수", "목", "금", "토"])
    #expect(WeekRange.weekdayNames(start: .monday) == ["월", "화", "수", "목", "금", "토", "일"])
  }

  @Test func sundayBelongsToTheWeekItStarts() {
    let sunday = CalendarDate(year: 2026, month: 11, day: 29)
    #expect(WeekRange.containing(sunday).first == sunday)
    // 월요일 시작이면 일요일은 그 주의 마지막 날이다.
    #expect(WeekRange.containing(sunday, start: .monday).last == sunday)
    #expect(WeekRange.containing(sunday, start: .monday).first == CalendarDate(year: 2026, month: 11, day: 23))
  }

  @Test func saturdayBelongsToTheSameSundayWeek() {
    let saturday = CalendarDate(year: 2026, month: 12, day: 5)
    #expect(WeekRange.containing(saturday).first == CalendarDate(year: 2026, month: 11, day: 29))
    // 월요일 시작이면 토요일은 같은 주(11/30~12/6)다.
    #expect(WeekRange.containing(saturday, start: .monday).first == CalendarDate(year: 2026, month: 11, day: 30))
  }

  @Test func everyDateOfAWeekGivesTheSameWeek() {
    let week = WeekRange.containing(tuesday)
    for date in week {
      #expect(WeekRange.containing(date) == week)
    }
  }

  @Test func daysAreConsecutive() {
    let days = WeekRange.containing(CalendarDate(year: 2026, month: 12, day: 31))
    for (offset, day) in days.enumerated() {
      #expect(day == days[0].adding(days: offset))
    }
  }

  @Test func weekCrossesTheYearBoundary() {
    let days = WeekRange.containing(CalendarDate(year: 2026, month: 12, day: 31))
    #expect(days.first == CalendarDate(year: 2026, month: 12, day: 27))
    #expect(days.last == CalendarDate(year: 2027, month: 1, day: 2))
  }

  @Test func leapDayStaysInItsWeek() {
    let days = WeekRange.containing(CalendarDate(year: 2028, month: 2, day: 29))
    #expect(days.contains(CalendarDate(year: 2028, month: 2, day: 29)))
    #expect(days.first == CalendarDate(year: 2028, month: 2, day: 27))
    #expect(days.last == CalendarDate(year: 2028, month: 3, day: 4))
  }

  @Test func titleAcrossTwoMonths() {
    #expect(WeekRange.title(WeekRange.containing(tuesday)) == "11월 29일 - 12월 5일")
  }

  @Test func titleInsideOneMonthStillNamesBothMonths() {
    let days = WeekRange.containing(CalendarDate(year: 2026, month: 12, day: 9))
    #expect(WeekRange.title(days) == "12월 6일 - 12월 12일")
  }

  @Test func titleAcrossTheYearAddsTheYears() {
    let days = WeekRange.containing(CalendarDate(year: 2026, month: 12, day: 31))
    #expect(WeekRange.title(days) == "2026년 12월 27일 - 2027년 1월 2일")
  }

  @Test func titleOfNothingIsEmpty() {
    #expect(WeekRange.title([]) == "")
  }
}
