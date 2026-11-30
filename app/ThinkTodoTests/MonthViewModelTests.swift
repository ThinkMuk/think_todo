import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@MainActor
@Suite struct MonthViewModelTests {
  private let day = CalendarDate(year: 2026, month: 12, day: 1)  // 화요일
  private let stamp = Date(timeIntervalSince1970: 1_790_000_000)

  /// 테스트 중의 `AppEnvironment`는 메모리 저장소로 조립된다.
  private func makeModel(year: Int = 2026, month: Int = 12) throws -> (model: MonthViewModel, service: TodoService) {
    let service = try AppEnvironment(mode: .test).service
    return (MonthViewModel(service: service, year: year, month: month), service)
  }

  /// 매일 반복하는 루틴. `day`부터 후보가 된다.
  private func makeRoutine(_ title: String) -> Routine {
    Routine(
      id: UUID(), title: title, memo: nil, categoryId: nil, weekdays: [1, 2, 3, 4, 5, 6, 7],
      startDate: day, sortOrder: 0, isActive: true, createdAt: stamp, updatedAt: stamp)
  }

  @Test func monthShowsDoneOverTotalPerDay() async throws {
    let (model, service) = try makeModel()
    let first = try await service.addTodo(title: "가", date: day, categoryId: nil)
    _ = try await service.addTodo(title: "나", date: day, categoryId: nil)
    _ = try await service.addTodo(title: "다", date: day.adding(days: 2), categoryId: nil)
    _ = try await service.addTodo(title: "다음 달", date: CalendarDate(year: 2027, month: 1, day: 1), categoryId: nil)
    try await service.toggleDone(first.id)

    await model.load()

    let firstDay = try #require(model.progress(on: day))
    #expect(firstDay.done == 1)
    #expect(firstDay.total == 2)
    let thirdDay = try #require(model.progress(on: day.adding(days: 2)))
    #expect(thirdDay.done == 0)
    #expect(thirdDay.total == 1)
    #expect(model.progress(on: day.adding(days: 1)) == nil)  // 할 일이 없는 날
    #expect(model.progress(on: CalendarDate(year: 2027, month: 1, day: 1)) == nil)  // 다른 달
    #expect(model.errorMessage == nil)
  }

  @Test func monthIgnoresCandidates() async throws {
    let (model, service) = try makeModel()
    let routine = makeRoutine("스트레칭")
    try await service.save(routine: routine)

    await model.load()
    #expect(model.progress.isEmpty)  // 매일 후보가 떠도 달력에는 세지 않는다

    // 받아들인 날만 할 일이 되어 센다.
    try await service.accept(routine: routine, on: day)
    await model.load()
    #expect(model.progress.keys.sorted() == [day])
    #expect(model.progress(on: day)?.total == 1)
  }

  @Test func cellsPadTheFirstWeekToItsWeekday() throws {
    // 2026-12-01은 화요일이고 한 주는 일요일에 시작하므로 앞에 빈 칸이 둘 있다.
    let (model, _) = try makeModel()
    let cells = model.cells
    #expect(cells.prefix(2).allSatisfy { $0 == nil })
    #expect(cells[2] == day)
    #expect(cells.compactMap { $0 }.count == 31)
    #expect(cells.compactMap { $0 }.last == CalendarDate(year: 2026, month: 12, day: 31))
  }

  @Test func movingMonthWrapsTheYearAndReloads() async throws {
    let (model, service) = try makeModel()
    _ = try await service.addTodo(title: "새해", date: CalendarDate(year: 2027, month: 1, day: 5), categoryId: nil)

    await model.moveMonth(by: 1)
    #expect(model.year == 2027)
    #expect(model.month == 1)
    #expect(model.progress(on: CalendarDate(year: 2027, month: 1, day: 5))?.total == 1)

    await model.moveMonth(by: -2)
    #expect(model.year == 2026)
    #expect(model.month == 11)
  }

  @Test func showMovesToTheMonthOfADate() throws {
    let (model, _) = try makeModel(year: 2030, month: 3)
    model.show(day)
    #expect(model.year == 2026)
    #expect(model.month == 12)
  }
}
