import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 위젯 대형의 달 격자(`MonthGrid`). 일요일에 시작하는 주 배열이고, 앱 달력(`MonthViewModel.cells`)과 같은 배치여야 한다.
@Suite struct MonthGridTests {
  private func grid(_ year: Int, _ month: Int) -> MonthGrid {
    MonthGrid(year: year, month: month)
  }

  @Test func december2026StartsOnTuesdayAndHasFiveWeeks() {
    // 2026-12-01은 화요일. 일요일 시작이면 앞에 빈칸 둘.
    let december = grid(2026, 12)

    #expect(december.firstWeekday == 2)
    #expect(december.dayCount == 31)
    #expect(december.weekCount == 5)
    #expect(december.weeks[0] == [nil, nil] + (1...5).map { CalendarDate(year: 2026, month: 12, day: $0) })
    #expect(december.weeks[4].compactMap { $0 }.last == CalendarDate(year: 2026, month: 12, day: 31))
  }

  @Test func everyWeekHasSevenCells() {
    for number in 1...12 {
      #expect(grid(2026, number).weeks.allSatisfy { $0.count == 7 })
    }
  }

  @Test func weekCountIsFourFiveOrSix() {
    // 2026-02: 일요일 시작, 28일 -> 4주. 2026-03: 일요일 시작 31일 -> 5주.
    #expect(grid(2026, 2).weekCount == 4)
    #expect(grid(2026, 3).weekCount == 5)
    // 2026-08: 토요일 시작, 31일 -> 6주(토 + 30일이 5주를 넘는다).
    #expect(grid(2026, 8).weekCount == 6)
    // 2026-05: 금요일 시작, 31일 -> 6주.
    #expect(grid(2026, 5).weekCount == 6)
  }

  @Test func firstWeekdayIsSundayZeroThroughSaturdaySix() {
    #expect(grid(2026, 2).firstWeekday == 0, "2026-02-01은 일요일")
    #expect(grid(2026, 6).firstWeekday == 1, "2026-06-01은 월요일")
    #expect(grid(2026, 8).firstWeekday == 6, "2026-08-01은 토요일")
  }

  @Test func leapYearFebruaryHasTwentyNineDays() {
    #expect(grid(2028, 2).dayCount == 29)
    #expect(grid(2026, 2).dayCount == 28)
    #expect(grid(2100, 2).dayCount == 28, "100의 배수는 윤년이 아니다")
    #expect(grid(2000, 2).dayCount == 29, "400의 배수는 윤년이다")
    // 2028-02-01은 화요일이라 빈칸 둘 + 29일 = 31칸, 5주.
    #expect(grid(2028, 2).weekCount == 5)
    #expect(grid(2028, 2).weeks.flatMap { $0 }.compactMap { $0 }.last == CalendarDate(year: 2028, month: 2, day: 29))
  }

  @Test func aFourWeekMonthIsASundayStartingFebruaryOfACommonYear() {
    var fourWeekMonths: [String] = []
    for year in 2020...2040 {
      for month in 1...12 where grid(year, month).weekCount == 4 {
        fourWeekMonths.append("\(year)-\(month)")
      }
    }
    #expect(fourWeekMonths.allSatisfy { $0.hasSuffix("-2") }, "4주는 2월에만 나온다")
    #expect(fourWeekMonths.contains("2026-2"))
    #expect(!fourWeekMonths.contains("2028-2"), "윤년 2월은 29일이라 4주가 못 된다")
  }

  @Test func daysAreInOrderWithoutGapsAndPaddedWithNilOnlyAtTheEnds() {
    let month = grid(2026, 9)
    let flat = month.weeks.flatMap { $0 }
    let days = flat.compactMap { $0 }

    #expect(days == (1...30).map { CalendarDate(year: 2026, month: 9, day: $0) })
    #expect(flat.prefix(month.firstWeekday).allSatisfy { $0 == nil })
    #expect(flat.dropFirst(month.firstWeekday).prefix(30).allSatisfy { $0 != nil })
    #expect(flat.dropFirst(month.firstWeekday + 30).allSatisfy { $0 == nil })
  }

  @Test func yearBoundariesAreNormalized() {
    #expect(MonthGrid(year: 2026, month: 13) == grid(2027, 1))
    #expect(MonthGrid(year: 2026, month: 0) == grid(2025, 12))
  }

  @Test func containsReportsOnlyTheMonthsOwnDays() {
    let december = grid(2026, 12)

    #expect(december.contains(CalendarDate(year: 2026, month: 12, day: 15)))
    #expect(!december.contains(CalendarDate(year: 2026, month: 11, day: 30)))
    #expect(!december.contains(CalendarDate(year: 2027, month: 12, day: 15)))
  }

  @MainActor
  @Test func layoutMatchesTheAppCalendarCells() throws {
    // 앱 달력(`MonthViewModel.cells`)과 같은 칸 배치다. 뒤쪽 빈칸만 격자가 주 단위로 채워 더 가진다.
    let environment = try AppEnvironment(mode: .test)
    for (year, month) in [(2026, 2), (2026, 8), (2026, 12), (2027, 1), (2028, 2), (2100, 2)] {
      let viewModel = MonthViewModel(service: environment.service, year: year, month: month)
      let cells = viewModel.cells
      let flat = grid(year, month).weeks.flatMap { $0 }

      #expect(Array(flat.prefix(cells.count)) == cells, "\(year)-\(month)")
      #expect(flat.dropFirst(cells.count).allSatisfy { $0 == nil })
      #expect(flat.count - cells.count < 7)
    }
  }
}
