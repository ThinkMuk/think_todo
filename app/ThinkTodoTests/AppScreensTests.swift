import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// `AppScreens`가 오늘로 보는 날짜. 테스트가 날짜가 바뀐 것을 흉내 내려고 값을 바꾼다.
@MainActor
private final class DayClock {
  var date: CalendarDate

  init(_ date: CalendarDate) {
    self.date = date
  }
}

@MainActor
@Suite struct AppScreensTests {
  private let dec3 = CalendarDate(year: 2026, month: 12, day: 3)
  private let dec4 = CalendarDate(year: 2026, month: 12, day: 4)
  private let stamp = Date(timeIntervalSince1970: 1_790_000_000)

  /// 준비물은 `RootView` 미리보기와 같다. 시계는 `dec3`에서 시작한다.
  private func makeScreens() throws -> (screens: AppScreens, environment: AppEnvironment, clock: DayClock) {
    let clock = DayClock(dec3)
    let environment = try AppEnvironment(mode: .test)
    let scheduler = SyncScheduler(connection: EnvironmentSyncConnection(environment))
    let screens = AppScreens(environment: environment, scheduler: scheduler, now: { clock.date })
    return (screens, environment, clock)
  }

  @Test func writeOnTodayReachesPickedAndMonth() async throws {
    let (screens, _, _) = try makeScreens()
    await screens.reloadAll()

    #expect(await screens.today.addTodo(title: "운동", categoryId: nil))
    await screens.pendingReload?.value

    #expect(screens.picked.snapshot.groups.flatMap(\.todos).map(\.title) == ["운동"])
    #expect(screens.month.progress(on: dec3)?.total == 1)
    #expect(screens.month.progress(on: dec3)?.done == 0)

    let id = try #require(screens.today.snapshot.groups.first?.todos.first?.id)
    await screens.today.toggle(id)
    await screens.pendingReload?.value

    #expect(screens.month.progress(on: dec3)?.done == 1)
    #expect(screens.picked.todo(id: id)?.isDone == true)
  }

  @Test func writeOnPickedReachesTodayAndMonth() async throws {
    let (screens, _, _) = try makeScreens()
    await screens.reloadAll()
    #expect(await screens.picked.addTodo(title: "청소", categoryId: nil))
    await screens.pendingReload?.value
    let id = try #require(screens.picked.snapshot.groups.first?.todos.first?.id)
    #expect(screens.today.todo(id: id) != nil)

    #expect(await screens.picked.postpone(id, to: dec4))
    await screens.pendingReload?.value

    #expect(screens.today.todo(id: id) == nil)
    #expect(screens.month.progress(on: dec4)?.total == 1)
    #expect(screens.month.progress(on: dec3) == nil)
  }

  @Test func categoryColorChangeReachesMonth() async throws {
    let (screens, environment, _) = try makeScreens()
    let category = TodoCategory(
      id: UUID(), name: "집", color: "#F2C94C", sortOrder: 0, createdAt: stamp, updatedAt: stamp)
    #expect(await screens.manage.save(category: category))
    await screens.pendingReload?.value
    // 세그먼트는 완료한 할 일이 있는 카테고리에만 생긴다.
    let todo = try await environment.service.addTodo(title: "빨래", date: dec3, categoryId: category.id)
    try await environment.service.toggleDone(todo.id)
    await screens.reloadAll()
    #expect(screens.month.progress(on: dec3)?.segments.map(\.colorHex) == ["#F2C94C"])

    var recolored = category
    recolored.color = "#56CCF2"
    #expect(await screens.manage.save(category: recolored, editing: category))
    await screens.pendingReload?.value

    #expect(screens.month.progress(on: dec3)?.segments.map(\.colorHex) == ["#56CCF2"])
  }

  @Test func dayChangeMovesTodayButNotPicked() async throws {
    let (screens, _, clock) = try makeScreens()
    await screens.reloadAll()
    #expect(screens.today.date == dec3)

    clock.date = dec4
    await screens.refreshForToday()

    #expect(screens.today.date == dec4)
    #expect(screens.todayDate == dec4)
    #expect(screens.today.snapshot.date == dec4)
    #expect(screens.picked.date == dec3)
  }

  @Test func refreshOnSameDayKeepsDate() async throws {
    let (screens, environment, _) = try makeScreens()
    await screens.reloadAll()
    #expect(screens.today.snapshot.totalCount == 0)

    // 화면을 거치지 않고 저장소에 직접 넣는다(다른 기기에서 들어온 것처럼).
    _ = try await environment.service.addTodo(title: "직접", date: dec3, categoryId: nil)
    await screens.refreshForToday()

    #expect(screens.today.date == dec3)
    #expect(screens.todayDate == dec3)
    #expect(screens.today.snapshot.groups.flatMap(\.todos).map(\.title) == ["직접"])
  }

  @Test func pickDoesNotMoveTheShownMonth() async throws {
    let (screens, _, _) = try makeScreens()
    await screens.month.moveMonth(by: 1)
    #expect(screens.month.year == 2027)
    #expect(screens.month.month == 1)

    let target = CalendarDate(year: 2026, month: 12, day: 10)
    await screens.pick(target)

    #expect(screens.month.year == 2027)
    #expect(screens.month.month == 1)
    #expect(screens.picked.date == target)
    #expect(screens.today.date == dec3)
  }

  @Test func onlyTodayModelLoadsPast() async throws {
    let (screens, environment, _) = try makeScreens()
    _ = try await environment.service.addTodo(title: "어제 일", date: dec3.adding(days: -1), categoryId: nil)
    await screens.reloadAll()

    #expect(screens.today.past.map(\.todo.title) == ["어제 일"])
    #expect(screens.picked.past.isEmpty)
  }

  /// 오늘 탭의 체크가 `reloadAll`을 띄워도(화면이 읽는 도중 끼어들어도) 끝낸 지난 할 일은 자리에 남는다.
  @Test func checkedPastTodoStaysInPlaceAfterReloadAll() async throws {
    let (screens, environment, _) = try makeScreens()
    let past = try await environment.service.addTodo(
      title: "어제 일", date: dec3.adding(days: -1), categoryId: nil)
    await screens.reloadAll()

    await screens.today.toggle(past.id)
    await screens.pendingReload?.value

    #expect(screens.today.briefing.overdue.map(\.id) == [past.id])
    #expect(screens.today.briefing.overdueCount == 0)
    #expect(screens.today.kept == [past.id])

    screens.today.settle()
    #expect(screens.today.briefing.overdue.isEmpty)
  }
}
