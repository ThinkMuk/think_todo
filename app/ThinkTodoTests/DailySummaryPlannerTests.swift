import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct DailySummaryPlannerTests {
  private let today = CalendarDate(year: 2026, month: 12, day: 1)
  private let eight = (hour: 8, minute: 0)

  /// 남은 개수 `remaining`개인 날의 요약. 완료는 1개로 둔다.
  private func summary(remaining: Int) -> (done: Int, total: Int) {
    (done: 1, total: remaining + 1)
  }

  // MARK: - 계획

  @Test func skipsDaysWithNoRemainingTodos() {
    let tomorrow = today.adding(days: 1)
    let dayAfter = today.adding(days: 2)
    let plan = DailySummaryPlanner.plan(
      from: today, time: eight,
      summaries: [
        today: (done: 2, total: 2),  // 전부 끝냈다
        tomorrow: (done: 1, total: 3),
        dayAfter: (done: 0, total: 0),  // 할 일이 없다
        // today+3부터는 요약 자체가 없다
      ],
      titles: [today: [], tomorrow: ["빨래", "청소"]])

    #expect(plan.map(\.date) == [tomorrow])
  }

  @Test func bodyListsFirstTwoTitlesAndRemainder() {
    let plan = DailySummaryPlanner.plan(
      from: today, time: eight,
      summaries: [today: (done: 1, total: 5)],
      titles: [today: ["빨래", "청소", "메일", "운동"]])

    #expect(plan.map(\.body) == ["오늘 할 일 4개: 빨래, 청소 외 2개"])
  }

  @Test func bodyHandlesOneTwoAndThreeTodos() {
    let all = ["빨래", "청소", "메일"]
    func body(remaining: Int) -> String? {
      DailySummaryPlanner.plan(
        from: today, time: eight,
        summaries: [today: (done: 0, total: remaining)],
        titles: [today: Array(all.prefix(remaining))]
      ).first?.body
    }

    #expect(body(remaining: 1) == "오늘 할 일 1개: 빨래")
    #expect(body(remaining: 2) == "오늘 할 일 2개: 빨래, 청소")
    #expect(body(remaining: 3) == "오늘 할 일 3개: 빨래, 청소 외 1개")
  }

  /// 개수는 요약(전체-완료)이 정한다. 제목은 이름을 대는 데만 쓴다.
  @Test func countComesFromSummaryAndTitlesOnlyNameThem() {
    let tomorrow = today.adding(days: 1)
    let dayAfter = today.adding(days: 2)
    let plan = DailySummaryPlanner.plan(
      from: today, time: eight,
      summaries: [
        today: (done: 0, total: 3),  // 제목이 모자란다: 이름 하나, 나머지는 "외"로
        tomorrow: (done: 0, total: 2),  // 제목이 더 많다: 개수는 요약대로
        dayAfter: (done: 1, total: 3),  // 제목이 없다: 개수만
      ],
      titles: [
        today: ["빨래"],
        tomorrow: ["빨래", "청소", "메일"],
      ])

    #expect(
      plan.map(\.body) == [
        "오늘 할 일 3개: 빨래 외 2개",
        "오늘 할 일 2개: 빨래, 청소",
        "오늘 할 일 2개",
      ])
  }

  /// 요약에 없는 날은 제목이 있어도 알리지 않는다(요약이 남은 개수의 기준이다).
  @Test func titlesWithoutSummaryDoNotMakeANotification() {
    let plan = DailySummaryPlanner.plan(
      from: today, time: eight, summaries: [:], titles: [today: ["빨래"]])
    #expect(plan.isEmpty)
  }

  @Test func plansSevenDays() {
    var summaries: [CalendarDate: (done: Int, total: Int)] = [:]
    var titles: [CalendarDate: [String]] = [:]
    for offset in 0...8 {  // 8일째(today+8)까지 넣어도 7일까지만 계획한다
      let date = today.adding(days: offset)
      summaries[date] = (done: 0, total: 1)
      titles[date] = ["일\(offset)"]
    }

    let plan = DailySummaryPlanner.plan(
      from: today, time: (hour: 7, minute: 30), summaries: summaries, titles: titles)

    #expect(plan.map(\.date) == (0..<7).map { today.adding(days: $0) })
    #expect(plan.allSatisfy { $0.hour == 7 && $0.minute == 30 })
    #expect(plan.map(\.body) == (0..<7).map { "오늘 할 일 1개: 일\($0)" })
  }

  @Test func daysParameterLimitsTheWindow() {
    var summaries: [CalendarDate: (done: Int, total: Int)] = [:]
    for offset in 0..<7 { summaries[today.adding(days: offset)] = (done: 0, total: 1) }
    let plan = DailySummaryPlanner.plan(
      from: today, days: 3, time: eight, summaries: summaries, titles: [:])
    #expect(plan.map(\.date) == (0..<3).map { today.adding(days: $0) })
  }

  // MARK: - 식별자

  @Test func identifierIsDerivedFromTheDate() {
    #expect(DailySummaryPlanner.identifier(for: today) == "daily-summary-2026-12-01")
    #expect(DailySummaryPlanner.identifierPrefix == "daily-summary-")

    let yearEnd = CalendarDate(year: 2026, month: 12, day: 30)
    let plan = DailySummaryPlanner.plan(
      from: yearEnd, time: eight,
      summaries: [yearEnd.adding(days: 3): (done: 0, total: 1)], titles: [:])
    #expect(plan.map(\.identifier) == ["daily-summary-2027-01-02"])
  }

  // MARK: - 발화 시각

  @Test func triggerComponentsAreGregorianYearMonthDayHourMinute() throws {
    let planned = PlannedNotification(date: today, hour: 8, minute: 5, body: "본문")
    let components = planned.triggerComponents
    #expect(components.calendar?.identifier == .gregorian)
    #expect(components.year == 2026)
    #expect(components.month == 12)
    #expect(components.day == 1)
    #expect(components.hour == 8)
    #expect(components.minute == 5)
  }

  @Test func fireDateUsesTheGivenCalendarsTimeZone() throws {
    var seoul = Calendar(identifier: .gregorian)
    seoul.timeZone = try #require(TimeZone(identifier: "Asia/Seoul"))
    let planned = PlannedNotification(date: today, hour: 8, minute: 0, body: "본문")

    let fire = try #require(planned.fireDate(calendar: seoul))
    // 2026-12-01 08:00 KST = 2026-11-30 23:00 UTC
    #expect(fire == Date(timeIntervalSince1970: 1_796_079_600))
  }

  // MARK: - 남은 할 일 수집(화면 순서, 완료·후보 제외)

  private let stamp = Date(timeIntervalSince1970: 1_790_000_000)

  private func category(_ name: String, sortOrder: Int) -> TodoCategory {
    TodoCategory(
      id: UUID(), name: name, color: "#F2C94C", sortOrder: sortOrder, createdAt: stamp, updatedAt: stamp)
  }

  /// 매일 반복하는 루틴. 결정하지 않으면 그날의 후보가 된다.
  private func routine(_ title: String) -> Routine {
    Routine(
      id: UUID(), title: title, memo: nil, categoryId: nil, weekdays: [1, 2, 3, 4, 5, 6, 7],
      startDate: CalendarDate(year: 2026, month: 12, day: 1), sortOrder: 0, isActive: true,
      createdAt: stamp, updatedAt: stamp)
  }

  @MainActor
  @Test func excludesDoneAndCandidates() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let tomorrow = today.adding(days: 1)

    let finished = try await service.addTodo(title: "끝낸 일", date: today, categoryId: nil)
    try await service.toggleDone(finished.id)
    let deleted = try await service.addTodo(title: "지운 일", date: today, categoryId: nil)
    try await service.delete(todo: deleted.id)
    _ = try await service.addTodo(title: "남은 일 1", date: today, categoryId: nil)
    _ = try await service.addTodo(title: "남은 일 2", date: today, categoryId: nil)
    _ = try await service.addTodo(title: "내일 일", date: tomorrow, categoryId: nil)
    try await service.save(routine: routine("스트레칭"))  // 결정하지 않은 후보: 오늘도 내일도 후보다
    let accepted = routine("산책")
    try await service.save(routine: accepted)
    _ = try await service.accept(routine: accepted, on: today)  // 받아들이면 할 일이 된다

    let collected = DailySummaryCollector.collect(
      from: today, days: 7, all: try await environment.store.fetchAll())

    #expect(collected.titles[today] == ["남은 일 1", "남은 일 2", "산책"])
    #expect(collected.summaries[today]?.done == 1)
    #expect(collected.summaries[today]?.total == 4, "후보와 지운 것은 세지 않는다")
    #expect(collected.titles[tomorrow] == ["내일 일"])
    #expect(collected.summaries[tomorrow]?.total == 1)
    #expect(collected.summaries[today.adding(days: 2)] == nil, "후보만 있는 날은 요약이 없다")
    #expect(collected.titles[today.adding(days: 2)] == [])

    let plan = DailySummaryPlanner.plan(
      from: today, time: eight, summaries: collected.summaries, titles: collected.titles)
    #expect(plan.map(\.body) == ["오늘 할 일 3개: 남은 일 1, 남은 일 2 외 1개", "오늘 할 일 1개: 내일 일"])
  }

  @MainActor
  @Test func collectedTitlesFollowTheScreenOrder() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let home = category("집", sortOrder: 0)
    let work = category("일", sortOrder: 1)
    try await service.save(category: work)
    try await service.save(category: home)
    _ = try await service.addTodo(title: "미분류", date: today, categoryId: nil)
    _ = try await service.addTodo(title: "일 하나", date: today, categoryId: work.id)
    _ = try await service.addTodo(title: "집 하나", date: today, categoryId: home.id)
    _ = try await service.addTodo(title: "집 둘", date: today, categoryId: home.id)

    let collected = DailySummaryCollector.collect(
      from: today, days: 1, all: try await environment.store.fetchAll())

    // 하루 화면과 같다: 카테고리 순, 미분류는 맨 뒤, 그룹 안은 추가한 순서.
    #expect(collected.titles[today] == ["집 하나", "집 둘", "일 하나", "미분류"])
  }
}

@Suite struct NotificationSchedulerTests {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return calendar
  }

  private func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
  }

  private func planned(day: Int, hour: Int = 8, minute: Int = 0) -> PlannedNotification {
    PlannedNotification(
      date: CalendarDate(year: 2026, month: 12, day: day), hour: hour, minute: minute, body: "\(day)일")
  }

  @Test func dropsNotificationsWhoseTimeHasPassed() async {
    let center = InMemoryNotificationCenter()
    let scheduler = NotificationScheduler(center: center)
    // 12월 1일 9시 정각: 오늘 8시는 지났고, 9시 정각도 "지금"이라 걸지 않는다(미래만 건다).
    let now = date(1, 9, 0)

    await scheduler.reschedule(
      [planned(day: 1, hour: 8), planned(day: 1, hour: 9), planned(day: 1, hour: 9, minute: 1), planned(day: 2)],
      now: now, calendar: calendar)

    #expect(
      await center.pendingIdentifiers().sorted() == [
        "daily-summary-2026-12-01", "daily-summary-2026-12-02",
      ])
    let kept = await center.notifications.first { $0.date.day == 1 }
    #expect(kept?.hour == 9 && kept?.minute == 1)
  }

  @Test func keepsTodayWhenTheTimeIsStillAhead() async {
    let center = InMemoryNotificationCenter()
    let scheduler = NotificationScheduler(center: center)

    await scheduler.reschedule([planned(day: 1, hour: 8)], now: date(1, 7, 59), calendar: calendar)

    #expect(await center.pendingIdentifiers() == ["daily-summary-2026-12-01"])
  }

  @Test func rescheduleReplacesOnlyItsOwnPendingNotifications() async {
    let center = InMemoryNotificationCenter()
    await center.seedPending(identifier: "other-reminder")
    await center.seedPending(identifier: "daily-summary-2026-11-30")  // 지난 계획의 것
    await center.seedPending(identifier: "daily-summary-2026-12-01")
    await center.seedPending(identifier: "daily-summary")  // 접두사(끝의 -)가 다르면 자기 것이 아니다
    let scheduler = NotificationScheduler(center: center)

    await scheduler.reschedule([planned(day: 3)], now: date(2, 12, 0), calendar: calendar)

    #expect(
      await center.pendingIdentifiers().sorted() == [
        "daily-summary", "daily-summary-2026-12-03", "other-reminder",
      ])
  }

  @Test func rescheduleTwiceDoesNotDuplicate() async {
    let center = InMemoryNotificationCenter()
    let scheduler = NotificationScheduler(center: center)
    let plan = [planned(day: 2), planned(day: 3)]

    await scheduler.reschedule(plan, now: date(1, 12, 0), calendar: calendar)
    await scheduler.reschedule(plan, now: date(1, 12, 0), calendar: calendar)

    #expect(await center.pendingIdentifiers().count == 2)
  }

  @Test func removeAllClearsOnlyItsOwnNotifications() async {
    let center = InMemoryNotificationCenter()
    await center.seedPending(identifier: "other-reminder")
    let scheduler = NotificationScheduler(center: center)
    await scheduler.reschedule([planned(day: 2)], now: date(1, 12, 0), calendar: calendar)

    await scheduler.removeAll()

    #expect(await center.pendingIdentifiers() == ["other-reminder"])
  }

  @Test func emptyPlanClearsStaleOwnNotifications() async {
    let center = InMemoryNotificationCenter()
    let scheduler = NotificationScheduler(center: center)
    await scheduler.reschedule([planned(day: 2)], now: date(1, 12, 0), calendar: calendar)

    await scheduler.reschedule([], now: date(1, 12, 0), calendar: calendar)

    #expect(await center.pendingIdentifiers().isEmpty)
  }
}
