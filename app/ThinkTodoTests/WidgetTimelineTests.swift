import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 위젯 타임라인 항목의 시각과 내용(`TodayTimeline.entryDates`, `slots`, `entries(slots:…)`).
/// 항목은 지금, 고른 날이 살아 있다면 그 만료 시각, 다음 자정이다(구현 계획 결정 8).
@Suite struct WidgetTimelineTests {
  private let seoul: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return calendar
  }()

  private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
    seoul.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
  }

  private func day(_ year: Int, _ month: Int, _ day: Int) -> CalendarDate {
    CalendarDate(year: year, month: month, day: day)
  }

  private func stored(_ chosen: CalendarDate, writtenAt: Date) -> SelectedDay.Stored {
    SelectedDay.Stored(day: chosen, writtenAt: writtenAt)
  }

  // MARK: - 항목 시각

  @Test func withoutASelectionTheEntriesAreNowAndNextMidnight() {
    let now = date(2026, 12, 2, 14, 30)

    #expect(TodayTimeline.entryDates(now: now, selectionExpiry: nil, calendar: seoul) == [now, date(2026, 12, 3)])
  }

  @Test func aLiveSelectionAddsItsExpiryBetweenNowAndMidnight() {
    let now = date(2026, 12, 2, 10, 5)
    let expiry = date(2026, 12, 2, 11, 0)

    #expect(
      TodayTimeline.entryDates(now: now, selectionExpiry: expiry, calendar: seoul)
        == [now, expiry, date(2026, 12, 3)])
  }

  @Test func anExpiryOnMidnightIsNotListedTwice() {
    let now = date(2026, 12, 2, 23, 30)

    #expect(
      TodayTimeline.entryDates(now: now, selectionExpiry: date(2026, 12, 3), calendar: seoul)
        == [now, date(2026, 12, 3)])
  }

  @Test func anExpiryAtOrBeforeNowOrAfterMidnightIsLeftOut() {
    let now = date(2026, 12, 2, 10, 5)
    let midnight = date(2026, 12, 3)

    #expect(TodayTimeline.entryDates(now: now, selectionExpiry: now, calendar: seoul) == [now, midnight])
    #expect(TodayTimeline.entryDates(now: now, selectionExpiry: date(2026, 12, 2, 9, 0), calendar: seoul) == [now, midnight])
    #expect(TodayTimeline.entryDates(now: now, selectionExpiry: date(2026, 12, 3, 0, 30), calendar: seoul) == [now, midnight])
  }

  @Test func entryDatesAreStrictlyIncreasing() {
    let now = date(2026, 12, 2, 10, 5)
    let dates = TodayTimeline.entryDates(now: now, selectionExpiry: date(2026, 12, 2, 11, 0), calendar: seoul)

    #expect(zip(dates, dates.dropFirst()).allSatisfy { $0 < $1 })
  }

  @Test func reloadComesAfterTheLastEntry() {
    let now = date(2026, 12, 31, 23, 59)
    let dates = TodayTimeline.entryDates(now: now, selectionExpiry: nil, calendar: seoul)
    let reload = TodayTimeline.reloadDate(after: now, calendar: seoul)

    #expect(dates.last == date(2027, 1, 1))
    #expect(reload == date(2027, 1, 2), "마지막 항목(자정)이 지난 그다음 자정에 새로 받는다")
    #expect(dates.allSatisfy { $0 < reload })
  }

  @Test func reloadDateFollowsTheCalendarsTimeZoneAcrossDaylightSaving() {
    var newYork = Calendar(identifier: .gregorian)
    newYork.timeZone = TimeZone(identifier: "America/New_York")!
    func at(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
      newYork.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    #expect(TodayTimeline.reloadDate(after: at(11, 1, 12), calendar: newYork) == at(11, 3))
    #expect(TodayTimeline.reloadDate(after: at(3, 7, 12), calendar: newYork) == at(3, 9))
  }

  // MARK: - 항목마다의 날

  @Test func slotsResolveEachEntrysTodayAndChosenDay() {
    let now = date(2026, 12, 2, 10, 5)
    let record = stored(day(2026, 12, 5), writtenAt: date(2026, 12, 2, 10, 0))

    let slots = TodayTimeline.slots(now: now, stored: record, calendar: seoul)

    #expect(
      slots == [
        TodayTimeline.Slot(date: now, today: day(2026, 12, 2), selected: day(2026, 12, 5)),
        TodayTimeline.Slot(date: date(2026, 12, 2, 11, 0), today: day(2026, 12, 2), selected: day(2026, 12, 2)),
        TodayTimeline.Slot(date: date(2026, 12, 3), today: day(2026, 12, 3), selected: day(2026, 12, 3)),
      ])
  }

  @Test func slotsWithoutASelectionFollowToday() {
    let now = date(2026, 12, 2, 22, 0)

    let slots = TodayTimeline.slots(now: now, stored: nil, calendar: seoul)

    #expect(
      slots == [
        TodayTimeline.Slot(date: now, today: day(2026, 12, 2), selected: day(2026, 12, 2)),
        TodayTimeline.Slot(date: date(2026, 12, 3), today: day(2026, 12, 3), selected: day(2026, 12, 3)),
      ])
  }

  @Test func anExpiredSelectionIsIgnored() {
    let now = date(2026, 12, 2, 12, 0)
    let record = stored(day(2026, 12, 5), writtenAt: date(2026, 12, 2, 10, 0))

    let slots = TodayTimeline.slots(now: now, stored: record, calendar: seoul)

    #expect(slots.map(\.selected) == [day(2026, 12, 2), day(2026, 12, 3)])
    #expect(slots.count == 2, "이미 만료돼서 만료 시각 항목이 없다")
  }

  @Test func theMidnightEntryOfAMonthEndStartsTheNewMonth() {
    let now = date(2026, 12, 31, 23, 30)
    let record = stored(day(2026, 12, 20), writtenAt: date(2026, 12, 31, 23, 10))

    let slots = TodayTimeline.slots(now: now, stored: record, calendar: seoul)

    #expect(slots.map(\.today) == [day(2026, 12, 31), day(2027, 1, 1)])
    #expect(slots.map(\.selected) == [day(2026, 12, 20), day(2027, 1, 1)], "자정에는 달이 바뀌어 오늘로 돌아온다")
  }

  // MARK: - 항목 만들기

  private func row(_ title: String, done: Bool = false) -> TodayEntry.Row {
    TodayEntry.Row(id: UUID(), title: title, isDone: done, colorHex: nil)
  }

  @Test func entriesCarryTheirOwnDaysTodosAndTheMonthsProgress() {
    let now = date(2026, 12, 2, 10, 5)
    let record = stored(day(2026, 12, 5), writtenAt: date(2026, 12, 2, 10, 0))
    let slots = TodayTimeline.slots(now: now, stored: record, calendar: seoul)
    let todayRows = [row("오늘 일")]
    let chosenRows = [row("고른 날 일"), row("고른 날 일 2", done: true)]
    let tomorrowRows = [row("내일 일")]
    let progress: [CalendarDate: DayProgress] = [
      day(2026, 12, 2): DayProgress(total: 1, segments: []),
      day(2026, 12, 5): DayProgress(total: 2, segments: [.init(colorHex: nil, done: 1)]),
    ]

    let entries = TodayTimeline.entries(
      slots: slots, style: .translucent,
      contents: [
        day(2026, 12, 2): .todos(todayRows), day(2026, 12, 5): .todos(chosenRows),
        day(2026, 12, 3): .todos(tomorrowRows),
      ],
      progress: progress)

    #expect(entries.map(\.date) == slots.map(\.date))
    #expect(entries.map(\.content) == [.todos(todayRows), .todos(todayRows), .todos(tomorrowRows)])
    #expect(entries.map(\.selectedDay) == [day(2026, 12, 5), day(2026, 12, 2), day(2026, 12, 3)])
    #expect(entries.map(\.selectedContent) == [.todos(chosenRows), .todos(todayRows), .todos(tomorrowRows)])
    #expect(entries.allSatisfy { $0.style == .translucent })
    #expect(entries.map(\.today) == [day(2026, 12, 2), day(2026, 12, 2), day(2026, 12, 3)])
    #expect(entries.allSatisfy { $0.monthProgress == progress })
  }

  @Test func entriesKeepOnlyTheirOwnMonthsProgress() {
    let now = date(2026, 12, 31, 23, 30)
    let slots = TodayTimeline.slots(now: now, stored: nil, calendar: seoul)
    let december = day(2026, 12, 31)
    let january = day(2027, 1, 1)
    let progress: [CalendarDate: DayProgress] = [
      december: DayProgress(total: 3, segments: []),
      january: DayProgress(total: 1, segments: []),
    ]

    let entries = TodayTimeline.entries(slots: slots, style: .standard, contents: [:], progress: progress)

    #expect(entries[0].monthProgress == [december: DayProgress(total: 3, segments: [])])
    #expect(entries[1].monthProgress == [january: DayProgress(total: 1, segments: [])])
  }

  @Test func entriesWithoutLoadedContentAreStoreUnavailable() {
    let now = date(2026, 12, 2, 9, 0)
    let slots = TodayTimeline.slots(now: now, stored: nil, calendar: seoul)

    let entries = TodayTimeline.entries(slots: slots, style: .standard, contents: [:], progress: [:])

    #expect(entries.map(\.content) == [.storeUnavailable, .storeUnavailable])
    #expect(entries.map(\.selectedContent) == [.storeUnavailable, .storeUnavailable])
    #expect(entries.allSatisfy { $0.monthProgress.isEmpty })
  }

  @Test func theDaysToLoadAreTheDistinctTodaysAndChosenDays() {
    let now = date(2026, 12, 2, 10, 5)
    let record = stored(day(2026, 12, 5), writtenAt: date(2026, 12, 2, 10, 0))
    let slots = TodayTimeline.slots(now: now, stored: record, calendar: seoul)

    #expect(
      TodayTimeline.daysToLoad(slots) == [day(2026, 12, 2), day(2026, 12, 3), day(2026, 12, 5)])
    #expect(TodayTimeline.monthsToLoad(slots).map { "\($0.year)-\($0.month)" } == ["2026-12"])
  }

  @Test func theMonthsToLoadIncludeTheNextMonthAcrossAMonthEnd() {
    let slots = TodayTimeline.slots(now: date(2026, 12, 31, 23, 30), stored: nil, calendar: seoul)

    #expect(TodayTimeline.monthsToLoad(slots).map { "\($0.year)-\($0.month)" } == ["2026-12", "2027-1"])
  }

  // MARK: - 새 항목의 기본값

  @Test func anEntryBuiltWithoutExtrasShowsTodayAsTheChosenDay() {
    let now = date(2026, 12, 2, 9, 0)
    let content = TodayEntry.Content.todos([row("a")])

    let entry = TodayEntry(date: now, content: content, today: day(2026, 12, 2))

    #expect(entry.style == .standard)
    #expect(entry.selectedDay == day(2026, 12, 2))
    #expect(entry.selectedContent == content)
    #expect(entry.monthProgress.isEmpty)
  }
}
