import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 위젯 대형에서 고른 날(`SelectedDay`). 앱 그룹 `UserDefaults`에 날짜와 적은 시각을 적고,
/// 자정이 지나거나 1시간이 넘으면 오늘로 돌아온다(설계 5절).
@Suite struct SelectedDayTests {
  private let seoul: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return calendar
  }()

  private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, _ second: Int = 0) -> Date {
    seoul.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
  }

  private func day(_ year: Int, _ month: Int, _ day: Int) -> CalendarDate {
    CalendarDate(year: year, month: month, day: day)
  }

  private func stored(_ chosen: CalendarDate, writtenAt: Date) -> SelectedDay.Stored {
    SelectedDay.Stored(day: chosen, writtenAt: writtenAt)
  }

  // MARK: - 만료 시각

  @Test func expiryIsOneHourAfterWriting() {
    let written = date(2026, 12, 2, 10, 0)

    #expect(SelectedDay.expiry(of: stored(day(2026, 12, 5), writtenAt: written), calendar: seoul) == date(2026, 12, 2, 11, 0))
    #expect(SelectedDay.lifetime == 60 * 60)
  }

  @Test func expiryIsTheNextMidnightWhenThatComesFirst() {
    // 23:30에 적으면 1시간 뒤(00:30)보다 자정(00:00)이 먼저다.
    let written = date(2026, 12, 2, 23, 30)

    #expect(SelectedDay.expiry(of: stored(day(2026, 12, 5), writtenAt: written), calendar: seoul) == date(2026, 12, 3))
  }

  @Test func expiryWhenOneHourLandsExactlyOnMidnight() {
    let written = date(2026, 12, 2, 23, 0)

    #expect(SelectedDay.expiry(of: stored(day(2026, 12, 5), writtenAt: written), calendar: seoul) == date(2026, 12, 3))
  }

  @Test func expiryOfAWriteExactlyAtMidnightIsOneHourLater() {
    // 정각 자정에 적은 날은 "다음 자정"이 24시간 뒤라 1시간이 먼저다.
    let written = date(2026, 12, 3)

    #expect(SelectedDay.expiry(of: stored(day(2026, 12, 5), writtenAt: written), calendar: seoul) == date(2026, 12, 3, 1, 0))
  }

  // MARK: - 고른 날이 살아 있는 동안

  @Test func chosenDayHoldsWhileWithinTheHour() {
    let record = stored(day(2026, 12, 5), writtenAt: date(2026, 12, 2, 10, 0))

    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 2, 10, 0), calendar: seoul) == day(2026, 12, 5))
    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 2, 10, 30), calendar: seoul) == day(2026, 12, 5))
    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 2, 10, 59, 59), calendar: seoul) == day(2026, 12, 5))
  }

  @Test func chosenDayReturnsToTodayAtExactlyOneHour() {
    let record = stored(day(2026, 12, 5), writtenAt: date(2026, 12, 2, 10, 0))

    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 2, 11, 0), calendar: seoul) == day(2026, 12, 2), "만료 시각 그 순간부터 오늘")
    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 2, 11, 0, 1), calendar: seoul) == day(2026, 12, 2))
    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 2, 15, 0), calendar: seoul) == day(2026, 12, 2))
  }

  @Test func chosenDayReturnsToTodayWhenMidnightPassesBeforeTheHour() {
    let record = stored(day(2026, 12, 5), writtenAt: date(2026, 12, 2, 23, 30))

    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 2, 23, 59, 59), calendar: seoul) == day(2026, 12, 5))
    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 3, 0, 0), calendar: seoul) == day(2026, 12, 3), "자정이 지나면 새 오늘")
    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 3, 0, 10), calendar: seoul) == day(2026, 12, 3))
  }

  @Test func nothingStoredMeansToday() {
    #expect(SelectedDay.effectiveDay(stored: nil, now: date(2026, 12, 2, 9), calendar: seoul) == day(2026, 12, 2))
  }

  @Test func aWriteFromAnEarlierDayIsLongGone() {
    let record = stored(day(2026, 12, 5), writtenAt: date(2026, 12, 1, 10, 0))

    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 2, 9, 0), calendar: seoul) == day(2026, 12, 2))
  }

  @Test func aWriteInTheFutureIsTreatedAsExpired() {
    // 시계를 되돌렸을 때 낡은 값이 오래 남지 않게 한다.
    let record = stored(day(2026, 12, 5), writtenAt: date(2026, 12, 2, 10, 0))

    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 2, 9, 0), calendar: seoul) == day(2026, 12, 2))
  }

  // MARK: - 달이 바뀔 때

  @Test func monthChangeAtMidnightReturnsToTheNewToday() {
    // 12월 31일 23:30에 12월 31일을 골랐다. 1월 1일 0시가 되면 새 달의 오늘이다.
    let record = stored(day(2026, 12, 31), writtenAt: date(2026, 12, 31, 23, 30))

    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 31, 23, 59), calendar: seoul) == day(2026, 12, 31))
    #expect(SelectedDay.effectiveDay(stored: record, now: date(2027, 1, 1, 0, 0), calendar: seoul) == day(2027, 1, 1))
  }

  @Test func aChosenDayOutsideTheVisibleMonthIsNeverShown() {
    // 달력은 이번 달만 그린다. 고른 날이 이번 달 밖이면(적은 지 얼마 안 됐어도) 오늘로 본다.
    let nextMonth = stored(day(2027, 1, 5), writtenAt: date(2026, 12, 2, 10, 0))
    let lastMonth = stored(day(2026, 11, 30), writtenAt: date(2026, 12, 2, 10, 0))
    let lastYear = stored(day(2025, 12, 2), writtenAt: date(2026, 12, 2, 10, 0))
    let now = date(2026, 12, 2, 10, 5)

    #expect(SelectedDay.effectiveDay(stored: nextMonth, now: now, calendar: seoul) == day(2026, 12, 2))
    #expect(SelectedDay.effectiveDay(stored: lastMonth, now: now, calendar: seoul) == day(2026, 12, 2))
    #expect(SelectedDay.effectiveDay(stored: lastYear, now: now, calendar: seoul) == day(2026, 12, 2), "달 숫자만 같은 해 다른 날도 거른다")
  }

  @Test func theTodayCellItselfCanBeChosen() {
    let record = stored(day(2026, 12, 2), writtenAt: date(2026, 12, 2, 10, 0))

    #expect(SelectedDay.effectiveDay(stored: record, now: date(2026, 12, 2, 10, 20), calendar: seoul) == day(2026, 12, 2))
  }

  @Test func theCalendarsTimeZoneDecidesTheDay() {
    // 뉴욕 달력에서는 23:10에 적으면 1시간(00:10)보다 뉴욕의 자정이 먼저다(서울 기준의 자정이 아니다).
    var newYork = Calendar(identifier: .gregorian)
    newYork.timeZone = TimeZone(identifier: "America/New_York")!
    let written = newYork.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 10))!
    let record = stored(day(2026, 12, 20), writtenAt: written)
    let beforeMidnight = newYork.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 59))!
    let afterMidnight = newYork.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 0, minute: 0))!

    #expect(SelectedDay.effectiveDay(stored: record, now: beforeMidnight, calendar: newYork) == day(2026, 12, 20))
    #expect(SelectedDay.effectiveDay(stored: record, now: afterMidnight, calendar: newYork) == day(2026, 12, 2))
  }

  // MARK: - 저장

  private func freshDefaults() -> (UserDefaults, cleanup: () -> Void) {
    let name = "SelectedDayTests-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    return (defaults, { defaults.removePersistentDomain(forName: name) })
  }

  @Test func writtenDayReadsBackWithItsTime() {
    let (defaults, cleanup) = freshDefaults()
    defer { cleanup() }
    let written = date(2026, 12, 2, 10, 0)

    SelectedDay.write(day(2026, 12, 5), at: written, to: defaults)

    #expect(SelectedDay.read(from: defaults) == stored(day(2026, 12, 5), writtenAt: written))
    #expect(defaults.string(forKey: SelectedDay.dayKey) == "2026-12-05", "yyyy-MM-dd 문자열로 적는다")
    #expect(defaults.object(forKey: SelectedDay.writtenAtKey) as? Date == written)
  }

  @Test func theLatestWriteWins() {
    let (defaults, cleanup) = freshDefaults()
    defer { cleanup() }

    SelectedDay.write(day(2026, 12, 5), at: date(2026, 12, 2, 10, 0), to: defaults)
    SelectedDay.write(day(2026, 12, 9), at: date(2026, 12, 2, 10, 20), to: defaults)

    #expect(SelectedDay.read(from: defaults) == stored(day(2026, 12, 9), writtenAt: date(2026, 12, 2, 10, 20)))
  }

  @Test func readsNilWhenNothingWasWritten() {
    let (defaults, cleanup) = freshDefaults()
    defer { cleanup() }

    #expect(SelectedDay.read(from: defaults) == nil)
  }

  @Test func readsNilForAHalfWrittenOrBrokenRecord() {
    let (defaults, cleanup) = freshDefaults()
    defer { cleanup() }

    defaults.set("2026-12-05", forKey: SelectedDay.dayKey)
    #expect(SelectedDay.read(from: defaults) == nil, "적은 시각이 없으면 언제 만료되는지 모른다")

    defaults.set(date(2026, 12, 2, 10, 0), forKey: SelectedDay.writtenAtKey)
    #expect(SelectedDay.read(from: defaults) != nil)

    defaults.set("2026-02-30", forKey: SelectedDay.dayKey)
    #expect(SelectedDay.read(from: defaults) == nil, "없는 날짜")
    defaults.set("12/05", forKey: SelectedDay.dayKey)
    #expect(SelectedDay.read(from: defaults) == nil, "다른 꼴")
  }

  @Test func theKeysAreDistinctAndNamespaced() {
    #expect(SelectedDay.dayKey != SelectedDay.writtenAtKey)
    #expect(SelectedDay.dayKey.hasPrefix("widget."))
    #expect(SelectedDay.writtenAtKey.hasPrefix("widget."))
  }

  // MARK: - 링크

  @Test func dayLinkIsTheAddressTheAppOpensOnThatDay() {
    let link = TodayLink.day(day(2026, 12, 4))

    #expect(link.absoluteString == "thinktodo://day/2026-12-04")
    #expect(AppDeepLink(url: link) == .day(day(2026, 12, 4)))
  }
}
