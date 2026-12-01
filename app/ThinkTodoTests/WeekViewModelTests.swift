import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@MainActor
@Suite struct WeekViewModelTests {
  private let dec1 = CalendarDate(year: 2026, month: 12, day: 1)  // 화요일
  private let stamp = Date(timeIntervalSince1970: 1_790_000_000)

  /// 테스트 중의 `AppEnvironment`는 메모리 저장소로 조립된다.
  private func makeModel(
    date: CalendarDate? = nil, start: WeekStart = .sunday
  ) throws -> (model: WeekViewModel, service: TodoService) {
    let service = try AppEnvironment(mode: .test).service
    return (WeekViewModel(service: service, date: date ?? dec1, start: start), service)
  }

  private func makeCategory(_ name: String, sortOrder: Int) -> TodoCategory {
    TodoCategory(
      id: UUID(), name: name, color: "#F2C94C", sortOrder: sortOrder, createdAt: stamp, updatedAt: stamp)
  }

  @Test func startsWithTheWeekOfTheDateAndNothingRead() throws {
    let (model, _) = try makeModel()
    #expect(model.days.count == 7)
    #expect(model.days.first == CalendarDate(year: 2026, month: 11, day: 29))
    #expect(model.days.last == CalendarDate(year: 2026, month: 12, day: 5))
    #expect(model.snapshots.isEmpty)
    #expect(model.categories.isEmpty)
    #expect(model.errorMessage == nil)
  }

  @Test func mondayStartMovesTheWeek() throws {
    let (model, _) = try makeModel(start: .monday)
    #expect(model.days.first == CalendarDate(year: 2026, month: 11, day: 30))
    #expect(model.days.last == CalendarDate(year: 2026, month: 12, day: 6))
  }

  @Test func showMovesToTheWeekOfADate() throws {
    let (model, _) = try makeModel()
    model.show(CalendarDate(year: 2026, month: 12, day: 9))
    #expect(model.days.first == CalendarDate(year: 2026, month: 12, day: 6))
    #expect(model.days.count == 7)
  }

  @Test func showInTheSameWeekKeepsTheDays() throws {
    let (model, _) = try makeModel()
    let before = model.days
    model.show(CalendarDate(year: 2026, month: 12, day: 5))
    #expect(model.days == before)
  }

  @Test func showKeepsTheStartDay() throws {
    let (model, _) = try makeModel(start: .monday)
    model.show(CalendarDate(year: 2026, month: 12, day: 6))  // 일요일은 월요일 시작 주의 끝이다
    #expect(model.days.first == CalendarDate(year: 2026, month: 11, day: 30))
  }

  @Test func loadReadsEveryDayOfAWeekAcrossAMonthBoundary() async throws {
    let (model, service) = try makeModel()
    _ = try await service.addTodo(title: "11월 끝", date: CalendarDate(year: 2026, month: 11, day: 29), categoryId: nil)
    _ = try await service.addTodo(title: "12월 초", date: dec1, categoryId: nil)
    _ = try await service.addTodo(title: "다음 주", date: CalendarDate(year: 2026, month: 12, day: 6), categoryId: nil)

    await model.load()

    #expect(model.snapshots.map(\.date) == model.days)
    #expect(model.snapshots.map(\.totalCount) == [1, 0, 1, 0, 0, 0, 0])
    #expect(model.summary(filter: .all).totalCount == 2)
  }

  @Test func loadReadsAWeekAcrossTheYearBoundary() async throws {
    let (model, service) = try makeModel(date: CalendarDate(year: 2026, month: 12, day: 31))
    _ = try await service.addTodo(title: "연말", date: CalendarDate(year: 2026, month: 12, day: 31), categoryId: nil)
    _ = try await service.addTodo(title: "새해", date: CalendarDate(year: 2027, month: 1, day: 1), categoryId: nil)

    await model.load()

    #expect(model.days.first == CalendarDate(year: 2026, month: 12, day: 27))
    #expect(model.days.last == CalendarDate(year: 2027, month: 1, day: 2))
    #expect(model.snapshots.map(\.date) == model.days)
    #expect(model.snapshots.map(\.totalCount) == [0, 0, 0, 0, 1, 1, 0])
  }

  @Test func showThenLoadReadsTheNewWeek() async throws {
    let (model, service) = try makeModel()
    let target = CalendarDate(year: 2026, month: 12, day: 9)
    _ = try await service.addTodo(title: "다음 주 일", date: target, categoryId: nil)
    await model.load()
    #expect(model.summary(filter: .all).totalCount == 0)

    model.show(target)
    await model.load()

    #expect(model.snapshots.map(\.date) == model.days)
    #expect(model.summary(filter: .all).totalCount == 1)
  }

  @Test func categoriesAreLoadedAndCounted() async throws {
    let (model, service) = try makeModel()
    let home = makeCategory("집", sortOrder: 0)
    let study = makeCategory("공부", sortOrder: 1)
    try await service.save(category: study)
    try await service.save(category: home)
    let laundry = try await service.addTodo(title: "빨래", date: dec1, categoryId: home.id)
    _ = try await service.addTodo(title: "청소", date: dec1.adding(days: 1), categoryId: home.id)
    _ = try await service.addTodo(title: "산책", date: dec1, categoryId: nil)
    try await service.toggleDone(laundry.id)

    await model.load()

    #expect(model.categories.map(\.name) == ["집", "공부"])
    let summary = model.summary(filter: .all)
    #expect(summary.categories.map(\.name) == ["집", "공부", "미분류"])
    #expect(summary.categories.map(\.count) == [2, 0, 1])
    #expect(summary.totalCount == 3)
  }

  @Test func summaryFilterNarrowsDaysButNotCategories() async throws {
    let (model, service) = try makeModel()
    let home = makeCategory("집", sortOrder: 0)
    try await service.save(category: home)
    _ = try await service.addTodo(title: "빨래", date: dec1, categoryId: home.id)
    _ = try await service.addTodo(title: "산책", date: dec1, categoryId: nil)
    await model.load()

    let all = model.summary(filter: .all)
    let onlyHome = model.summary(filter: .category(home.id))
    #expect(all.days.map(\.total) == [0, 0, 2, 0, 0, 0, 0])
    #expect(onlyHome.days.map(\.total) == [0, 0, 1, 0, 0, 0, 0])
    #expect(onlyHome.categories == all.categories)
  }

  @Test func summaryBeforeLoadIsEmpty() throws {
    let (model, _) = try makeModel()
    let summary = model.summary(filter: .all)
    #expect(summary.days.isEmpty)
    #expect(summary.totalCount == 0)
  }

  /// 앞서 시작한 읽기가 늦게 끝나도 나중에 시작한 읽기의 결과(주)를 덮어쓰지 않는다.
  @Test func lateReadDoesNotOverwriteALaterOne() async throws {
    let (model, service) = try makeModel()
    _ = try await service.addTodo(title: "이번 주", date: dec1, categoryId: nil)
    let nextWeek = CalendarDate(year: 2026, month: 12, day: 9)
    _ = try await service.addTodo(title: "다음 주", date: nextWeek, categoryId: nil)

    let first = Task { await model.load() }
    model.show(nextWeek)
    await model.load()
    await first.value

    #expect(model.snapshots.map(\.date) == model.days)
    #expect(model.snapshots.flatMap(\.groups).flatMap(\.todos).map(\.title) == ["다음 주"])
  }
}
