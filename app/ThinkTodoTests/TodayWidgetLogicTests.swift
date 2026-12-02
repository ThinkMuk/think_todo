import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 위젯 확장의 순수 계산(`TodayEntry.swift`, 이 테스트 타깃이 같은 파일을 함께 컴파일한다).
/// 위젯 화면과 저장소 열기(`TodayWidget.swift`)는 WidgetKit과 앱 그룹이 필요해 여기서 테스트하지 않는다.
@Suite struct TodayWidgetLogicTests {
  private let today = CalendarDate(year: 2026, month: 12, day: 1)

  private func rows(_ count: Int) -> [TodayEntry.Row] {
    (0..<count).map { TodayEntry.Row(id: UUID(), title: "할 일 \($0)", isDone: false, colorHex: nil) }
  }

  private func row(_ title: String, done: Bool = false, color: String? = nil) -> TodayEntry.Row {
    TodayEntry.Row(id: UUID(), title: title, isDone: done, colorHex: color)
  }

  // MARK: - 보일 줄과 "외 n개"

  @Test func showsEverythingWhenItFits() {
    let all = rows(2)
    let layout = TodayLayout(rows: all, capacity: 2)

    #expect(layout.visible == all)
    #expect(layout.hiddenRemainingCount == 0)
  }

  @Test func countsHiddenUnfinishedRowsNotHiddenDoneRows() {
    // 시안: 6개 중 1개 완료, 두 줄만 보인다 -> "외 3개". 안 한 5개 중 보이는 2개를 뺀 3이다(끝낸 줄은 세지 않는다).
    // `Row.rows(from:)` 순서: 안 한 것이 먼저, 끝낸 것이 뒤.
    let all = rows(5) + [row("끝낸 일", done: true)]
    let layout = TodayLayout(rows: all, capacity: 2)

    #expect(layout.visible == Array(all.prefix(2)))
    #expect(layout.hiddenRemainingCount == 3)
  }

  @Test func doneRowsFillTheSpaceTheUnfinishedLeaveAndAreNotCountedWhenHidden() {
    // 안 한 것이 하나뿐이면 둘째 줄은 끝낸 줄이 채운다. 가려진 끝낸 줄은 "남은" 수에 들지 않는다.
    let todo = row("할 일")
    let all = [todo, row("끝 1", done: true), row("끝 2", done: true), row("끝 3", done: true)]
    let layout = TodayLayout(rows: all, capacity: 2)

    #expect(layout.visible.map(\.title) == ["할 일", "끝 1"])
    #expect(layout.hiddenRemainingCount == 0)
  }

  @Test func capacityEdgesShowWhatFitsOrNothing() {
    let none = TodayLayout(rows: rows(3), capacity: 0)
    #expect(none.visible.isEmpty)
    #expect(none.hiddenRemainingCount == 3)

    let negative = TodayLayout(rows: rows(3), capacity: -2)
    #expect(negative.visible.isEmpty)
    #expect(negative.hiddenRemainingCount == 3)

    let one = TodayLayout(rows: rows(3), capacity: 1)
    #expect(one.visible.count == 1)
    #expect(one.hiddenRemainingCount == 2, "들어가는 줄이 줄면 외 n개가 그만큼 늘어난다")

    let empty = TodayLayout(rows: [], capacity: 2)
    #expect(empty.visible.isEmpty)
    #expect(empty.hiddenRemainingCount == 0)
  }

  // MARK: - 중형 세로 배치

  /// 배치가 안쪽 높이를 정확히 채우는지: 고정 요소 + 줄 + 간격의 합.
  private func total(_ metrics: TodayMediumMetrics, rows: Int) -> CGFloat {
    TodayMediumMetrics.fixedHeight + metrics.rowHeight * CGFloat(max(rows, 1)) + metrics.gaps.reduce(0, +)
  }

  @Test func mediumKeepsTwoRowsOnSmallScreensByShrinkingRows() {
    // SE 시뮬레이터(실측): 위젯 높이 146, 안쪽 114. 두 줄이 하한 24로 들어가고 남는 6이 세 틈에 2씩 간다.
    let se = TodayMediumMetrics(rowCount: 2, height: 114)
    #expect(se.rowHeight == 24)
    #expect(se.gaps == [2, 2, 2])
    #expect(total(se, rows: 2) == 114)

    // 줄이 28까지는 못 가는 중간 높이: 줄 높이는 24...28 안이고 28이면 두 줄과 최소 간격이 안 들어간다.
    let mid = TodayMediumMetrics(rowCount: 2, height: 123)
    #expect((24...28).contains(mid.rowHeight))
    #expect(mid.rowHeight < 28)
    #expect(total(mid, rows: 2) == 123)
  }

  @Test func mediumUsesFullRowHeightWhenThereIsRoom() {
    // 시안 높이 126: 줄 28, 간격 합 10(막대 아래 6 + 캡슐 위 4와 같다).
    let design = TodayMediumMetrics(rowCount: 2, height: 126)
    #expect(design.rowHeight == 28)
    #expect(design.gaps.reduce(0, +) == 10)

    // 큰 기기(17 Pro급, 안쪽 138)도 줄은 28이고 남는 높이가 한 곳에 몰리지 않는다.
    let large = TodayMediumMetrics(rowCount: 2, height: 138)
    #expect(large.rowHeight == 28)
    #expect(large.gaps == [8, 7, 7])
    #expect(total(large, rows: 2) == 138)
  }

  @Test func mediumSpreadsLeftoverHeightEvenlyAndWholePoints() {
    for height in stride(from: 108, through: 240, by: 1) {
      for rows in 1...2 {
        let metrics = TodayMediumMetrics(rowCount: rows, height: CGFloat(height))
        #expect(metrics.gaps.count == rows + 1)
        #expect(metrics.gaps.max()! - metrics.gaps.min()! <= 1, "높이 \(height), \(rows)줄")
        #expect(metrics.gaps.allSatisfy { $0 == $0.rounded() && $0 >= 0 })
        #expect(metrics.rowHeight == metrics.rowHeight.rounded())
        #expect((24...28).contains(metrics.rowHeight))
        #expect(total(metrics, rows: rows) == CGFloat(height), "높이 \(height), \(rows)줄")
      }
    }
  }

  @Test func mediumNeverShrinksRowsBelowTheFloorOrGoesNegative() {
    let tiny = TodayMediumMetrics(rowCount: 2, height: 90)
    #expect(tiny.rowHeight == 24)
    #expect(tiny.gaps == [0, 0, 0])

    let none = TodayMediumMetrics(rowCount: 0, height: 123)
    #expect(none.gaps.count == 2, "줄이 없어도 안내 글 한 줄 자리로 본다")
  }

  // MARK: - 중형 막대

  @Test func segmentsPutDoneFirstAndKeepRowOrder() {
    let sky = "#56CCF2"
    let green = "#6FCF97"
    // `Row.rows(from:)` 순서(안 한 것 먼저)로 들어와도 막대는 끝낸 조각이 앞이다. 시안: 끝낸 공부 -> 남은 운동, 집안일, 공부, 미분류.
    let segments = TodaySegments(rows: [
      row("운동", color: green), row("공부 1", color: sky), row("미분류"), row("공부 끝", done: true, color: sky),
    ])

    #expect(
      segments.pieces == [
        .init(colorHex: sky, isDone: true), .init(colorHex: green, isDone: false),
        .init(colorHex: sky, isDone: false), .init(colorHex: nil, isDone: false),
      ])
    #expect(segments.fraction == 0.25)
  }

  @Test func segmentsFallBackToOneRatioBarAboveTwelve() {
    let twelve = TodaySegments(rows: rows(12))
    #expect(twelve.pieces?.count == 12, "12개까지는 조각이다")

    let thirteen = TodaySegments(rows: rows(12) + [row("끝", done: true)])
    #expect(thirteen.pieces == nil, "13개부터는 비율 막대 하나")
    #expect(thirteen.fraction == 1.0 / 13.0)
  }

  @Test func segmentsForNoRowsAreAnEmptyTrack() {
    let segments = TodaySegments(rows: [])

    #expect(segments.pieces == nil)
    #expect(segments.fraction == 0)
  }

  // MARK: - 머리 날짜

  @Test func dateTextIsMonthDotDayAndAKoreanWeekday() {
    let seoul = calendar("Asia/Seoul")

    #expect(TodayDateText.short(date(seoul, 2026, 12, 1, 9), timeZone: seoul.timeZone) == "12.1 화")
    #expect(TodayDateText.short(date(seoul, 2026, 12, 6, 9), timeZone: seoul.timeZone) == "12.6 일")
    #expect(TodayDateText.short(date(seoul, 2026, 12, 7, 9), timeZone: seoul.timeZone) == "12.7 월")
    #expect(TodayDateText.short(date(seoul, 2027, 1, 1, 0, 5), timeZone: seoul.timeZone) == "1.1 금")
  }

  @Test func dateTextFollowsTheTimeZoneOfTheEntryDate() {
    // 같은 순간이 서울에서는 다음 날이다. 위젯은 이 시각의 "오늘"을 그린다.
    let newYork = calendar("America/New_York")
    let instant = date(newYork, 2026, 12, 1, 12)

    #expect(TodayDateText.short(instant, timeZone: newYork.timeZone) == "12.1 화")
    #expect(TodayDateText.short(instant, timeZone: TimeZone(identifier: "Asia/Seoul")!) == "12.2 수")
  }

  @Test func dateTextFromACalendarDateIsTheSameAsFromADate() {
    #expect(TodayDateText.short(CalendarDate(year: 2026, month: 12, day: 2)) == "12.2 수")
    #expect(TodayDateText.short(CalendarDate(year: 2027, month: 1, day: 1)) == "1.1 금")
  }

  @Test func monthTitleIsYearAndMonthWithoutPadding() {
    #expect(TodayDateText.monthTitle(CalendarDate(year: 2026, month: 12, day: 2)) == "2026년 12월")
    #expect(TodayDateText.monthTitle(CalendarDate(year: 2027, month: 1, day: 31)) == "2027년 1월")
  }

  @Test func listHeaderSaysTodayOnlyForToday() {
    let today = CalendarDate(year: 2026, month: 12, day: 2)

    #expect(TodayDateText.listHeader(for: today, today: today) == "오늘 · 12.2 수")
    #expect(TodayDateText.listHeader(for: CalendarDate(year: 2026, month: 12, day: 5), today: today) == "12.5 토")
  }

  @Test func spokenDayIsMonthAndDay() {
    #expect(TodayDateText.spoken(CalendarDate(year: 2026, month: 12, day: 5)) == "12월 5일")
  }

  // MARK: - 진행(링, 남은 개수, 문구)

  @Test func progressCountsRemainingAndDoneAcrossAllRows() {
    let progress = TodayProgress(rows: [row("a"), row("b", done: true), row("c"), row("d", done: true), row("e")])

    #expect(progress.total == 5)
    #expect(progress.done == 2)
    #expect(progress.remaining == 3)
    #expect(progress.ratioText == "2/5")
    #expect(progress.fraction == 0.4)
    #expect(!progress.isEmpty)
    #expect(!progress.isAllDone)
  }

  @Test func progressReadsAsOneSentence() {
    let progress = TodayProgress(rows: (0..<8).map { row("할 일 \($0)", done: $0 < 2) })

    #expect(progress.accessibilityLabel == "오늘 8개 중 2개 완료")
    #expect(progress.summaryText == "오늘 6개 남음")
  }

  @Test func allDoneShowsCheckStateAndItsSentence() {
    let progress = TodayProgress(rows: [row("a", done: true), row("b", done: true)])

    #expect(progress.isAllDone)
    #expect(progress.remaining == 0)
    #expect(progress.fraction == 1)
    #expect(progress.summaryText == "오늘 할 일을 다 했어요")
    #expect(progress.accessibilityLabel == "오늘 2개 중 2개 완료")
  }

  @Test func noTodosHasNoRingProgressAndItsOwnSentence() {
    let progress = TodayProgress(rows: [])

    #expect(progress.isEmpty)
    #expect(!progress.isAllDone, "할 일이 없는 것은 다 한 것이 아니다")
    #expect(progress.dayProgress == nil, "트랙만 그린다")
    #expect(progress.fraction == 0)
    #expect(progress.summaryText == "오늘 할 일이 없어요")
    #expect(progress.accessibilityLabel == "오늘 할 일이 없어요")
  }

  @Test func ringSegmentsFollowDoneRowsByColorRun() {
    let sky = "#56CCF2"
    let green = "#6FCF97"
    // `Row.rows(from:)`가 만드는 순서: 안 한 것 먼저, 끝낸 것은 카테고리 순(미분류 맨 뒤).
    let progress = TodayProgress(rows: [
      row("안 함", color: sky),
      row("하늘 1", done: true, color: sky), row("하늘 2", done: true, color: sky),
      row("초록", done: true, color: green),
      row("미분류", done: true),
    ])

    #expect(
      progress.dayProgress
        == DayProgress(
          total: 5,
          segments: [
            .init(colorHex: sky, done: 2), .init(colorHex: green, done: 1), .init(colorHex: nil, done: 1),
          ]))
  }

  @Test func ringWithNothingDoneHasNoSegments() {
    let progress = TodayProgress(rows: [row("a"), row("b")])

    #expect(progress.dayProgress == DayProgress(total: 2, segments: []))
    #expect(progress.fraction == 0)
  }

  @MainActor
  @Test func ringSegmentsMatchTheAppCalendarsRing() async throws {
    // 위젯 링은 앱 달력의 링과 같은 구간이어야 한다(같은 하루를 `monthProgress`와 `rows(from:)`로 각각 계산해 비교).
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let stamp = Date(timeIntervalSince1970: 1_700_000_000)
    let sky = TodoCategory(id: UUID(), name: "공부", color: "#56CCF2", sortOrder: 0, createdAt: stamp, updatedAt: stamp)
    let green = TodoCategory(id: UUID(), name: "운동", color: "#6FCF97", sortOrder: 1, createdAt: stamp, updatedAt: stamp)
    try await service.save(category: sky)
    try await service.save(category: green)
    let a = try await service.addTodo(title: "운동 1", date: today, categoryId: green.id)
    let b = try await service.addTodo(title: "공부 1", date: today, categoryId: sky.id)
    let c = try await service.addTodo(title: "미분류", date: today, categoryId: nil)
    _ = try await service.addTodo(title: "남은 것", date: today, categoryId: sky.id)
    for todo in [a, b, c] { try await service.toggleDone(todo.id) }

    let widget = TodayProgress(rows: TodayEntry.Row.rows(from: try await service.day(today))).dayProgress
    let calendar = try await service.monthProgress(year: today.year, month: today.month)[today]

    #expect(widget == calendar)
  }

  @Test func addLinkIsTheAddressTheAppOpensOnAddFocus() {
    #expect(AppDeepLink(url: TodayLink.add) == .add)
  }

  // MARK: - 오늘 목록

  @MainActor
  @Test func unfinishedComeFirstThenFinishedEachInSnapshotOrder() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let first = try await service.addTodo(title: "첫째", date: today, categoryId: nil)
    let second = try await service.addTodo(title: "둘째", date: today, categoryId: nil)
    let third = try await service.addTodo(title: "셋째", date: today, categoryId: nil)
    try await service.toggleDone(first.id)

    let result = TodayEntry.Row.rows(from: try await service.day(today))

    #expect(result.map(\.title) == ["둘째", "셋째", "첫째"])
    #expect(result.map(\.id) == [second.id, third.id, first.id])
    #expect(result.map(\.isDone) == [false, false, true])
  }

  @MainActor
  @Test func leavesOutOtherDaysDeletedTodosAndRoutineCandidates() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    _ = try await service.addTodo(title: "오늘", date: today, categoryId: nil)
    _ = try await service.addTodo(title: "내일", date: today.adding(days: 1), categoryId: nil)
    let deleted = try await service.addTodo(title: "지운 일", date: today, categoryId: nil)
    try await service.delete(todo: deleted.id)
    let stamp = Date(timeIntervalSince1970: 1_700_000_000)
    try await service.save(
      routine: Routine(
        id: UUID(), title: "스트레칭", memo: nil, categoryId: nil, weekdays: [1, 2, 3, 4, 5, 6, 7],
        startDate: today, sortOrder: 0, isActive: true, createdAt: stamp, updatedAt: stamp))

    let result = TodayEntry.Row.rows(from: try await service.day(today))

    #expect(result.map(\.title) == ["오늘"], "루틴 후보는 할 일이 아니라서 위젯에 나오지 않는다")
  }

  @MainActor
  @Test func rowsCarryTheirCategoryColorAndUncategorizedIsNil() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let stamp = Date(timeIntervalSince1970: 1_700_000_000)
    let study = TodoCategory(
      id: UUID(), name: "공부", color: "#56CCF2", sortOrder: 0, createdAt: stamp, updatedAt: stamp)
    try await service.save(category: study)
    let studied = try await service.addTodo(title: "공부 할 일", date: today, categoryId: study.id)
    _ = try await service.addTodo(title: "미분류 할 일", date: today, categoryId: nil)
    try await service.toggleDone(studied.id)

    let result = TodayEntry.Row.rows(from: try await service.day(today))

    // 끝낸 것은 뒤로 가도 자기 카테고리 색을 그대로 달고 있다.
    #expect(result.map(\.title) == ["미분류 할 일", "공부 할 일"])
    #expect(result.map(\.colorHex) == [nil, "#56CCF2"])
  }

  @MainActor
  @Test func togglingFlipsTheRowAndMovesItBehindTheUnfinished() async throws {
    // 위젯 체크 버튼이 하는 일: 같은 저장소에 toggleDone을 부르고 다시 읽는다.
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let one = try await service.addTodo(title: "하나", date: today, categoryId: nil)
    _ = try await service.addTodo(title: "둘", date: today, categoryId: nil)

    try await service.toggleDone(one.id)
    #expect(TodayEntry.Row.rows(from: try await service.day(today)).map(\.title) == ["둘", "하나"])

    try await service.toggleDone(one.id)
    #expect(TodayEntry.Row.rows(from: try await service.day(today)).map(\.title) == ["하나", "둘"])
  }

  // MARK: - 다음 자정

  private func calendar(_ identifier: String) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: identifier)!
    return calendar
  }

  private func date(
    _ calendar: Calendar, _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0
  ) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
  }

  @Test func nextMidnightIsTheStartOfTheFollowingDay() {
    let seoul = calendar("Asia/Seoul")

    #expect(
      TodayTimeline.nextMidnight(after: date(seoul, 2026, 12, 1, 14, 30), calendar: seoul)
        == date(seoul, 2026, 12, 2))
    #expect(
      TodayTimeline.nextMidnight(after: date(seoul, 2026, 12, 31, 23, 59), calendar: seoul)
        == date(seoul, 2027, 1, 1))
  }

  @Test func nextMidnightAfterExactlyMidnightIsTheNextOne() {
    let seoul = calendar("Asia/Seoul")

    #expect(
      TodayTimeline.nextMidnight(after: date(seoul, 2026, 12, 1), calendar: seoul) == date(seoul, 2026, 12, 2))
  }

  @Test func nextMidnightFollowsTheCalendarsTimeZoneAcrossDaylightSaving() {
    // 미국 서머타임이 끝나는 날(25시간)과 시작하는 날(23시간)에도 자정에 맞는다.
    let newYork = calendar("America/New_York")

    #expect(
      TodayTimeline.nextMidnight(after: date(newYork, 2026, 11, 1, 12), calendar: newYork)
        == date(newYork, 2026, 11, 2))
    #expect(
      TodayTimeline.nextMidnight(after: date(newYork, 2026, 3, 8, 12), calendar: newYork)
        == date(newYork, 2026, 3, 9))
  }

  // MARK: - 타임라인 항목

  @Test func timelineHoldsTodayNowAndTomorrowAtNextMidnight() {
    let seoul = calendar("Asia/Seoul")
    let now = date(seoul, 2026, 12, 1, 14, 30)
    let todayRows = [TodayEntry.Row(id: UUID(), title: "오늘 일", isDone: false, colorHex: nil)]
    let tomorrowRows = [TodayEntry.Row(id: UUID(), title: "내일 일", isDone: true, colorHex: "#56CCF2")]

    let entries = TodayTimeline.entries(
      now: now, today: .todos(todayRows), tomorrow: .todos(tomorrowRows), calendar: seoul)

    #expect(entries == [
      TodayEntry(date: now, content: .todos(todayRows)),
      TodayEntry(date: date(seoul, 2026, 12, 2), content: .todos(tomorrowRows)),
    ])
  }

  @Test func timelineEntriesCarryTheStoreUnavailableState() {
    let seoul = calendar("Asia/Seoul")
    let now = date(seoul, 2026, 12, 1, 9)

    let entries = TodayTimeline.entries(
      now: now, today: .storeUnavailable, tomorrow: .storeUnavailable, calendar: seoul)

    #expect(entries.map(\.content) == [.storeUnavailable, .storeUnavailable])
  }

  @Test func reloadComesAfterTheMidnightEntry() {
    let seoul = calendar("Asia/Seoul")
    let now = date(seoul, 2026, 12, 31, 23, 59)

    let entries = TodayTimeline.entries(now: now, today: .todos([]), tomorrow: .todos([]), calendar: seoul)
    let reload = TodayTimeline.reloadDate(after: now, calendar: seoul)

    #expect(entries[1].date == date(seoul, 2027, 1, 1))
    #expect(reload == date(seoul, 2027, 1, 2), "항목 둘이 다 지난 그다음 자정에 새로 받는다")
    #expect(entries.allSatisfy { $0.date < reload })
  }

  @Test func reloadDateFollowsTheCalendarsTimeZoneAcrossDaylightSaving() {
    let newYork = calendar("America/New_York")

    #expect(
      TodayTimeline.reloadDate(after: date(newYork, 2026, 11, 1, 12), calendar: newYork)
        == date(newYork, 2026, 11, 3))
    #expect(
      TodayTimeline.reloadDate(after: date(newYork, 2026, 3, 7, 12), calendar: newYork)
        == date(newYork, 2026, 3, 9))
  }

  @Test func timelineDaysAreTodayAndTheNextCalendarDay() {
    let seoul = calendar("Asia/Seoul")

    let days = TodayTimeline.days(now: date(seoul, 2026, 12, 1, 22), calendar: seoul)
    #expect(days.today == CalendarDate(year: 2026, month: 12, day: 1))
    #expect(days.tomorrow == CalendarDate(year: 2026, month: 12, day: 2))

    let yearEnd = TodayTimeline.days(now: date(seoul, 2026, 12, 31, 23, 59), calendar: seoul)
    #expect(yearEnd.today == CalendarDate(year: 2026, month: 12, day: 31))
    #expect(yearEnd.tomorrow == CalendarDate(year: 2027, month: 1, day: 1))
  }

  @MainActor
  @Test func tomorrowEntryShowsTomorrowsTodosNotYesterdaysList() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    _ = try await service.addTodo(title: "오늘 일", date: today, categoryId: nil)
    _ = try await service.addTodo(title: "내일 일", date: today.adding(days: 1), categoryId: nil)
    let seoul = calendar("Asia/Seoul")
    let now = date(seoul, 2026, 12, 1, 22)
    let days = TodayTimeline.days(now: now, calendar: seoul)

    let entries = TodayTimeline.entries(
      now: now,
      today: .todos(TodayEntry.Row.rows(from: try await service.day(days.today))),
      tomorrow: .todos(TodayEntry.Row.rows(from: try await service.day(days.tomorrow))),
      calendar: seoul)

    func titles(_ entry: TodayEntry) -> [String] {
      guard case .todos(let rows) = entry.content else { return [] }
      return rows.map(\.title)
    }
    #expect(titles(entries[0]) == ["오늘 일"])
    #expect(titles(entries[1]) == ["내일 일"])
  }

  // MARK: - 체크 버튼의 목표 상태

  private func stored(_ id: UUID, isDone: Bool, deleted: Bool = false) -> Todo {
    let stamp = Date(timeIntervalSince1970: 1_700_000_000)
    return Todo(
      id: id, date: today, title: "할 일", memo: nil, categoryId: nil, isDone: isDone,
      doneAt: isDone ? stamp : nil, sortOrder: 1, routineId: nil, createdAt: stamp, updatedAt: stamp,
      deletedAt: deleted ? stamp : nil)
  }

  @Test func togglesOnlyWhenStoredStateDiffersFromTarget() {
    let id = UUID()
    let open = [stored(id, isDone: false)]
    let done = [stored(id, isDone: true)]

    #expect(TodoToggle.shouldToggle(id, to: true, in: open))
    #expect(!TodoToggle.shouldToggle(id, to: false, in: open), "이미 안 한 상태면 쓰지 않는다")
    #expect(TodoToggle.shouldToggle(id, to: false, in: done))
    #expect(!TodoToggle.shouldToggle(id, to: true, in: done), "이미 한 상태면 쓰지 않는다")
  }

  @Test func doesNotToggleMissingOrDeletedTodos() {
    let id = UUID()

    #expect(!TodoToggle.shouldToggle(id, to: true, in: []))
    #expect(!TodoToggle.shouldToggle(id, to: true, in: [stored(UUID(), isDone: false)]))
    #expect(!TodoToggle.shouldToggle(id, to: true, in: [stored(id, isDone: false, deleted: true)]))
  }

  @MainActor
  @Test func pressingTheSameButtonTwiceChecksOnlyOnce() async throws {
    // 위젯 인텐트가 하는 일: 읽고, 목표와 다를 때만 toggleDone. 같은 버튼(목표 true)을 두 번 눌러도 완료로 남는다.
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let todo = try await service.addTodo(title: "하나", date: today, categoryId: nil)

    func press(to target: Bool) async throws {
      if TodoToggle.shouldToggle(todo.id, to: target, in: try await environment.store.fetchAll().todos) {
        try await service.toggleDone(todo.id)
      }
    }
    func isDone() async throws -> Bool? {
      try await environment.store.fetchAll().todos.first { $0.id == todo.id }?.isDone
    }

    try await press(to: true)
    let afterFirst = try await environment.store.fetchAll().todos.first { $0.id == todo.id }
    try await press(to: true)  // 화면이 낡아 같은 버튼이 한 번 더 눌렸다
    let afterSecond = try await environment.store.fetchAll().todos.first { $0.id == todo.id }

    #expect(afterFirst?.isDone == true)
    #expect(afterSecond?.isDone == true)
    #expect(afterSecond == afterFirst, "두 번째 누름은 아무것도 쓰지 않는다(updatedAt도 그대로)")

    try await press(to: false)
    #expect(try await isDone() == false)
  }
}
