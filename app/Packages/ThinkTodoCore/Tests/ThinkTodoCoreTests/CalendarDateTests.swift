import Foundation
import Testing

@testable import ThinkTodoCore

@Suite struct CalendarDateTests {
  @Test func calendarDateRoundTripIgnoresTimeZone() throws {
    // 문자열 <-> CalendarDate 변환은 시간대를 쓰지 않는 순수 산술이다.
    let date = try #require(CalendarDate("2026-12-01"))
    #expect(date.string == "2026-12-01")
    #expect(date == CalendarDate(year: 2026, month: 12, day: 1))

    let data = try JSONEncoder().encode([date])
    #expect(String(decoding: data, as: UTF8.self) == "[\"2026-12-01\"]")
    #expect(try JSONDecoder().decode([CalendarDate].self, from: data) == [date])

    // 서울은 이미 12/01, UTC는 아직 11/30인 같은 순간
    let now = Date(timeIntervalSince1970: 1_796_052_600)  // 2026-11-30T15:30:00Z
    let seoul = try #require(TimeZone(identifier: "Asia/Seoul"))
    #expect(CalendarDate.today(in: seoul, now: now) == CalendarDate("2026-12-01"))
    #expect(CalendarDate.today(in: TimeZone(identifier: "UTC")!, now: now) == CalendarDate("2026-11-30"))
  }

  @Test func addingDaysCrossesMonthAndYear() throws {
    let monthEnd = try #require(CalendarDate("2026-11-30"))
    #expect(monthEnd.adding(days: 1).string == "2026-12-01")
    #expect(try #require(CalendarDate("2026-12-31")).adding(days: 1).string == "2027-01-01")
    #expect(try #require(CalendarDate("2027-03-01")).adding(days: -1).string == "2027-02-28")
    #expect(try #require(CalendarDate("2028-02-28")).adding(days: 1).string == "2028-02-29")
    #expect(try #require(CalendarDate("2028-02-29")).adding(days: 1).string == "2028-03-01")
    #expect(try #require(CalendarDate("2026-01-01")).adding(days: -1).string == "2025-12-31")
    #expect(monthEnd.adding(days: 0) == monthEnd)
    #expect(monthEnd.adding(days: 365).string == "2027-11-30")
    #expect(monthEnd.adding(days: 400).adding(days: -400) == monthEnd)
  }

  @Test func isoWeekdayMondayIsOne() throws {
    #expect(try #require(CalendarDate("2026-11-30")).isoWeekday == 1)  // 월
    #expect(try #require(CalendarDate("2026-12-03")).isoWeekday == 4)  // 목
    #expect(try #require(CalendarDate("2026-12-06")).isoWeekday == 7)  // 일
    #expect(try #require(CalendarDate("1970-01-01")).isoWeekday == 4)  // 목
    #expect(try #require(CalendarDate("1969-12-31")).isoWeekday == 3)  // 수(에포크 이전)
  }

  @Test func parsingIsStrict() {
    for bad in [
      "", "2026-1-01", "2026-12-1", "26-12-01", "2026/12/01", "2026-12-01 ", " 2026-12-01",
      "2026-12-01T00:00:00Z", "2026-13-01", "2026-00-10", "2026-12-00", "2026-12-32",
      "2026-02-29", "2026-02-30", "2026-04-31", "2026-1２-01", "+026-12-01", "2026-12-0a",
    ] {
      #expect(CalendarDate(bad) == nil, "\(bad)")
    }
    #expect(CalendarDate("2028-02-29")?.string == "2028-02-29")
    #expect(CalendarDate("0001-01-01")?.string == "0001-01-01")
    #expect(CalendarDate("9999-12-31")?.string == "9999-12-31")
  }

  @Test func yearZeroIsRejectedWhenParsing() {
    // 계약 1장: 연도는 0001~9999. 0000년은 윤년이라 달력으로는 존재하지만 받지 않는다.
    #expect(CalendarDate("0000-01-01") == nil)
    #expect(CalendarDate("0000-02-29") == nil)
    #expect(CalendarDate("0000-12-31") == nil)
  }

  @Test func decodingInvalidStringThrows() {
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode([CalendarDate].self, from: Data("[\"2026-02-30\"]".utf8))
    }
    #expect(throws: DecodingError.self) {
      try JSONDecoder().decode([CalendarDate].self, from: Data("[\"0000-01-01\"]".utf8))
    }
  }

  @Test func contractRangeIsYears1Through9999() {
    #expect(CalendarDate(year: 1, month: 1, day: 1).isInContractRange)
    #expect(CalendarDate(year: 9999, month: 12, day: 31).isInContractRange)
    #expect(!CalendarDate(year: 0, month: 12, day: 31).isInContractRange)
    #expect(!CalendarDate(year: 10_000, month: 1, day: 1).isInContractRange)
    #expect(!CalendarDate(year: 10_240, month: 5, day: 1).isInContractRange)
    #expect(!CalendarDate(year: -5, month: 1, day: 1).isInContractRange)
  }

  @Test func addingDaysCanLeaveContractRangeAndIsReportedByIsInContractRange() throws {
    // `adding(days:)`는 범위를 지키지 않는다. 범위 밖이 되었는지는 `isInContractRange`로 확인한다.
    let last = try #require(CalendarDate("9999-12-31"))
    #expect(last.isInContractRange)
    #expect(last.adding(days: 1).string == "10000-01-01")
    #expect(!last.adding(days: 1).isInContractRange)
    #expect(last.adding(days: 1).adding(days: -1) == last)

    let first = try #require(CalendarDate("0001-01-01"))
    #expect(first.isInContractRange)
    #expect(first.adding(days: -1).string == "0000-12-31")
    #expect(!first.adding(days: -1).isInContractRange)
  }

  @Test func comparableOrdersByCalendarOrder() throws {
    let a = try #require(CalendarDate("2026-11-30"))
    let b = try #require(CalendarDate("2026-12-01"))
    let c = try #require(CalendarDate("2027-01-01"))
    #expect(a < b)
    #expect(b < c)
    #expect([c, a, b].sorted() == [a, b, c])
  }

  @Test func memberwiseInitNormalizesOutOfRangeComponents() {
    #expect(CalendarDate(year: 2026, month: 2, day: 30).string == "2026-03-02")
    #expect(CalendarDate(year: 2026, month: 13, day: 1).string == "2027-01-01")
    #expect(CalendarDate(year: 2026, month: 0, day: 1).string == "2025-12-01")
    #expect(CalendarDate(year: 2026, month: 12, day: 0).string == "2026-11-30")
  }
}
