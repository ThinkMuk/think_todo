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

  /// 새로 켜면 고른 날은 오늘이다(저장해 둔 날을 되살리지 않는다).
  @Test func startsWithTodayPicked() throws {
    let (screens, _, _) = try makeScreens()
    #expect(screens.todayDate == dec3)
    #expect(screens.picked.date == dec3)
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

  /// 딥링크(`thinktodo://day/...`)로 연 날: 고른 날과 달력이 보이는 달이 함께 그 날로 간다(`pick`은 달을 옮기지 않는다).
  @Test func openMovesPickedAndTheShownMonthToTheDate() async throws {
    let (screens, environment, _) = try makeScreens()
    let target = CalendarDate(year: 2027, month: 2, day: 9)
    _ = try await environment.service.addTodo(title: "먼 날", date: target, categoryId: nil)

    await screens.open(target)

    #expect(screens.picked.date == target)
    #expect(screens.picked.snapshot.groups.flatMap(\.todos).map(\.title) == ["먼 날"])
    #expect(screens.month.year == 2027)
    #expect(screens.month.month == 2)
    #expect(screens.month.progress(on: target)?.total == 1)
    // 오늘 탭은 그대로다.
    #expect(screens.today.date == dec3)
    #expect(screens.todayDate == dec3)
  }

  @Test func openInTheShownMonthKeepsTheMonthAndPicks() async throws {
    let (screens, _, _) = try makeScreens()
    let target = CalendarDate(year: 2026, month: 12, day: 20)

    await screens.open(target)

    #expect(screens.picked.date == target)
    #expect(screens.month.year == 2026)
    #expect(screens.month.month == 12)
  }

  /// 달력을 다른 달로 넘겨 둔 뒤에도 연 날의 달로 돌아온다.
  @Test func openBringsBackAMonthThatWasPagedAway() async throws {
    let (screens, _, _) = try makeScreens()
    await screens.month.moveMonth(by: 3)
    #expect(screens.month.month == 3)

    await screens.open(dec4)

    #expect(screens.month.year == 2026)
    #expect(screens.month.month == 12)
    #expect(screens.picked.date == dec4)
  }

  /// 앞으로 나올 때의 다시 읽기(`reloadAll`)가 연 날을 되돌리지 않는다(콜드 런치에서 둘이 겹친다).
  @Test func reloadAllAfterOpenKeepsTheOpenedDate() async throws {
    let (screens, _, _) = try makeScreens()
    let target = CalendarDate(year: 2027, month: 2, day: 9)

    await screens.open(target)
    await screens.refreshForToday()

    #expect(screens.picked.date == target)
    #expect(screens.month.year == 2027)
    #expect(screens.month.month == 2)
  }

  #if os(macOS)
    /// 맥은 사이드바의 주도 연 날을 따른다.
    @Test func openMovesTheWeekToo() async throws {
      let (screens, _, _) = try makeScreens()
      let target = CalendarDate(year: 2027, month: 2, day: 9)

      await screens.open(target)

      #expect(screens.week.days == WeekRange.containing(target))
    }
  #endif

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

  #if os(macOS)
    // MARK: - 맥 보드: 주

    private let dec2 = CalendarDate(year: 2026, month: 12, day: 2)
    private let dec10 = CalendarDate(year: 2026, month: 12, day: 10)

    private func titles(_ model: DayViewModel) -> [String] {
      model.snapshot.groups.flatMap(\.todos).map(\.title)
    }

    /// 주간 요약에서 그 날짜의 칸.
    private func weekDay(_ screens: AppScreens, _ date: CalendarDate) -> WeekSummary.Day? {
      screens.week.summary(filter: .all).days.first { $0.date == date }
    }

    @Test func weekStartsAroundTheTodayThatIsPicked() throws {
      let (screens, _, _) = try makeScreens()
      #expect(screens.picked.date == dec3)
      #expect(screens.week.days == WeekRange.containing(dec3))
    }

    @Test func pickMovesTheWeekAndReadsIt() async throws {
      let (screens, environment, _) = try makeScreens()
      _ = try await environment.service.addTodo(title: "전날", date: dec10.adding(days: -1), categoryId: nil)
      _ = try await environment.service.addTodo(title: "고른 날", date: dec10, categoryId: nil)
      _ = try await environment.service.addTodo(title: "다음 날", date: dec10.adding(days: 1), categoryId: nil)

      await screens.pick(dec10)

      #expect(screens.picked.date == dec10)
      #expect(screens.week.days == WeekRange.containing(dec10))
      #expect(titles(screens.picked) == ["고른 날"])
      #expect(screens.week.snapshots.map(\.date) == screens.week.days)
      #expect(screens.week.summary(filter: .all).totalCount == 3)
    }

    @Test func pickAcrossMonthAndYearBoundaries() async throws {
      let (screens, _, _) = try makeScreens()

      // 12/1: 주는 11/29부터.
      await screens.pick(CalendarDate(year: 2026, month: 12, day: 1))
      #expect(screens.week.days.first == CalendarDate(year: 2026, month: 11, day: 29))
      #expect(screens.week.days.last == CalendarDate(year: 2026, month: 12, day: 5))

      // 12/31: 주는 해를 넘는다.
      await screens.pick(CalendarDate(year: 2026, month: 12, day: 31))
      #expect(screens.week.days.first == CalendarDate(year: 2026, month: 12, day: 27))
      #expect(screens.week.days.last == CalendarDate(year: 2027, month: 1, day: 2))
      #expect(screens.week.snapshots.map(\.date) == screens.week.days)

      // 1/1: 같은 주다.
      await screens.pick(CalendarDate(year: 2027, month: 1, day: 1))
      #expect(screens.picked.date == CalendarDate(year: 2027, month: 1, day: 1))
      #expect(screens.week.days.first == CalendarDate(year: 2026, month: 12, day: 27))
    }

    @Test func pickLeavesTodayAndTheShownMonthAlone() async throws {
      let (screens, _, _) = try makeScreens()
      await screens.pick(dec10)
      #expect(screens.today.date == dec3)
      #expect(screens.month.month == 12)
    }

    @Test func writeOnPickedReachesWeekAndToday() async throws {
      let (screens, _, _) = try makeScreens()
      await screens.reloadAll()

      #expect(await screens.picked.addTodo(title: "운동", categoryId: nil))
      await screens.pendingReload?.value
      #expect(weekDay(screens, dec3)?.total == 1)
      #expect(weekDay(screens, dec3)?.done == 0)
      let id = try #require(screens.picked.snapshot.groups.first?.todos.first?.id)
      #expect(screens.today.todo(id: id)?.title == "운동")  // 고른 날이 오늘이면 오늘 탭에도 보인다

      await screens.picked.toggle(id)
      await screens.pendingReload?.value
      #expect(weekDay(screens, dec3)?.done == 1)
      #expect(screens.today.todo(id: id)?.isDone == true)
    }

    @Test func writeOnTodayReachesWeekAndPicked() async throws {
      let (screens, _, _) = try makeScreens()
      await screens.reloadAll()

      #expect(await screens.today.addTodo(title: "독서", categoryId: nil))
      await screens.pendingReload?.value

      #expect(weekDay(screens, dec3)?.total == 1)
      #expect(titles(screens.picked) == ["독서"])
    }

    /// 오늘이 아닌 날을 골라 체크해도 주 요약이 따라 바뀐다.
    @Test func checkOnAnotherPickedDayReachesTheWeek() async throws {
      let (screens, environment, _) = try makeScreens()
      let id = try await environment.service.addTodo(title: "어제 일", date: dec2, categoryId: nil).id
      await screens.pick(dec2)
      #expect(weekDay(screens, dec2)?.done == 0)

      await screens.picked.toggle(id)
      await screens.pendingReload?.value

      #expect(screens.picked.todo(id: id)?.isDone == true)
      #expect(weekDay(screens, dec2)?.total == 1)
      #expect(weekDay(screens, dec2)?.done == 1)
    }

    @Test func postponeFromPickedToTomorrowShowsUpInTheWeek() async throws {
      let (screens, _, _) = try makeScreens()
      await screens.reloadAll()
      #expect(await screens.picked.addTodo(title: "미룰 일", categoryId: nil))
      await screens.pendingReload?.value
      let id = try #require(screens.picked.snapshot.groups.first?.todos.first?.id)

      #expect(await screens.picked.postpone(id, to: dec4))
      await screens.pendingReload?.value

      #expect(screens.picked.todo(id: id) == nil)
      #expect(weekDay(screens, dec3)?.total == 0)
      #expect(weekDay(screens, dec4)?.total == 1)
    }

    @Test func reloadAllRereadsTheWeek() async throws {
      let (screens, environment, _) = try makeScreens()
      await screens.reloadAll()
      #expect(screens.week.summary(filter: .all).totalCount == 0)

      // 화면을 거치지 않고 저장소에 직접 넣는다(다른 기기에서 들어온 것처럼).
      _ = try await environment.service.addTodo(title: "전날", date: dec2, categoryId: nil)
      _ = try await environment.service.addTodo(title: "다음 날", date: dec4, categoryId: nil)
      _ = try await environment.service.addTodo(title: "주 끝", date: CalendarDate(year: 2026, month: 12, day: 5), categoryId: nil)
      await screens.reloadAll()

      #expect(screens.week.summary(filter: .all).totalCount == 3)
    }

    /// 자정을 넘겨도 고른 날은 따라 움직이지 않는 기존 규칙을 주도 따른다. 다시 읽기만 한다.
    @Test func dayChangeKeepsTheBoardAroundPickedAndRereads() async throws {
      let (screens, environment, clock) = try makeScreens()
      await screens.reloadAll()
      _ = try await environment.service.addTodo(title: "전날", date: dec2, categoryId: nil)

      clock.date = dec4
      await screens.refreshForToday()

      #expect(screens.today.date == dec4)
      #expect(screens.picked.date == dec3)
      #expect(screens.week.days == WeekRange.containing(dec3))
      #expect(weekDay(screens, dec2)?.total == 1)
    }

    /// 날을 연달아 골라 두 `pick`이 겹쳐도, 마지막에 고른 날이 이긴다. 늦게 끝난 앞 호출이 주를 옛 날짜로 되돌리지 않는다.
    /// 두 호출을 차례로 띄워(메인 액터가 먼저 띄운 것부터 시작한다) 마지막 호출이 `dec4`가 되게 한다.
    @Test func overlappingPicksLeaveTheBoardOnTheLastPickedDay() async throws {
      let (screens, _, _) = try makeScreens()

      let first = Task { await screens.pick(dec10) }
      let last = Task { await screens.pick(dec4) }
      await first.value
      await last.value

      #expect(screens.picked.date == dec4)
      #expect(screens.week.days == WeekRange.containing(dec4))
      // 앞 호출의 읽기 결과(`dec10` 쪽)가 뒤늦게 덮어쓰지 않았다.
      #expect(screens.picked.snapshot.date == dec4)
      #expect(screens.week.snapshots.map(\.date) == screens.week.days)
    }

    // MARK: - 맥 보드: 선택

    @Test func modelForSelectionFollowsTheOrigin() async throws {
      let (screens, _, _) = try makeScreens()
      let id = UUID()

      #expect(screens.model(for: MacSelection(id: id, origin: .overdue)) === screens.today)
      #expect(screens.model(for: MacSelection(id: id, origin: .day(dec3))) === screens.picked)
      // 고른 날이 아닌 날짜는 모델이 없다(전날·다음 날 칸은 없다).
      #expect(screens.model(for: MacSelection(id: id, origin: .day(dec2))) == nil)
      #expect(screens.model(for: MacSelection(id: id, origin: .day(dec4))) == nil)

      // 고른 날이 옮겨 가면 그 날짜를 든 모델이 바뀐다.
      await screens.pick(dec10)
      #expect(screens.model(for: MacSelection(id: id, origin: .day(dec10))) === screens.picked)
      #expect(screens.model(for: MacSelection(id: id, origin: .day(dec3))) == nil)
    }

    @Test func todoForSelectionLooksInTheModelOfItsOrigin() async throws {
      let (screens, environment, _) = try makeScreens()
      let service = environment.service
      let yesterday = try await service.addTodo(title: "전날 일", date: dec2, categoryId: nil)
      let current = try await service.addTodo(title: "고른 날 일", date: dec3, categoryId: nil)
      await screens.reloadAll()

      #expect(screens.todo(for: MacSelection(id: current.id, origin: .day(dec3)))?.title == "고른 날 일")

      // 고른 날이 아닌 날의 할 일은 어느 모델에도 없다.
      #expect(screens.todo(for: MacSelection(id: yesterday.id, origin: .day(dec2))) == nil)
      #expect(screens.todo(for: MacSelection(id: current.id, origin: .day(dec4))) == nil)
      // 없는 할 일.
      #expect(screens.todo(for: MacSelection(id: UUID(), origin: .day(dec3))) == nil)
    }

    /// 밀린 일은 오늘 모델이 든 지난 할 일(`past`)에서 찾는다. 고른 날이 어디든 같다.
    @Test func todoForOverdueSelectionFindsPastTodosOfToday() async throws {
      let (screens, environment, _) = try makeScreens()
      let old = try await environment.service.addTodo(title: "지난 일", date: dec3.adding(days: -5), categoryId: nil)
      await screens.reloadAll()
      await screens.pick(dec10)

      #expect(screens.todo(for: MacSelection(id: old.id, origin: .overdue))?.title == "지난 일")
      #expect(screens.todo(for: MacSelection(id: UUID(), origin: .overdue)) == nil)
    }

    /// 밀린 일 선택은 오늘 브리핑의 밀린 일 행에 있을 때만 이어진다. 방금 끝낸 행은 자리 정리(`settle`) 전까지 남는다.
    @Test func overdueSelectionFollowsTheBriefingRows() async throws {
      let (screens, environment, _) = try makeScreens()
      let old = try await environment.service.addTodo(title: "지난 일", date: dec3.adding(days: -2), categoryId: nil)
      await screens.reloadAll()
      let selection = MacSelection(id: old.id, origin: .overdue)
      #expect(screens.todo(for: selection)?.title == "지난 일")

      // 체크해도 행은 제자리에 남아 선택이 이어진다.
      await screens.today.toggle(old.id)
      await screens.pendingReload?.value
      #expect(screens.today.briefing.overdue.map(\.id) == [old.id])
      #expect(screens.todo(for: selection)?.isDone == true)

      // 자리 정리로 행이 빠지면 선택은 풀린다(상세가 스스로 닫히게).
      screens.today.settle()
      #expect(screens.today.briefing.overdue.isEmpty)
      #expect(screens.todo(for: selection) == nil)
    }

    /// 밀린 일을 오늘로 미루면 오늘 모델이 그 할 일을 들고 있어도 더는 밀린 일이 아니다.
    @Test func overdueSelectionEndsWhenPostponedToToday() async throws {
      let (screens, environment, _) = try makeScreens()
      let old = try await environment.service.addTodo(title: "지난 일", date: dec3.adding(days: -2), categoryId: nil)
      await screens.reloadAll()
      let selection = MacSelection(id: old.id, origin: .overdue)
      #expect(screens.todo(for: selection) != nil)

      #expect(await screens.today.postpone(old.id, to: dec3))
      await screens.pendingReload?.value

      #expect(screens.today.todo(id: old.id)?.date == dec3)  // 오늘 목록에는 보인다
      #expect(screens.today.briefing.overdue.isEmpty)
      #expect(screens.todo(for: selection) == nil)
    }

    // MARK: - 미루기 날짜 고르기의 달

    /// 날짜 고르기가 쓰는 달 모델은 사이드바의 달(`screens.month`)과 따로이고, 받은 날이 속한 달을 같은 저장소에서 읽는다.
    @Test func postponeMonthIsSeparateFromTheSidebarMonthAndReadsTheStore() async throws {
      let (screens, environment, _) = try makeScreens()
      let jan = CalendarDate(year: 2027, month: 1, day: 15)
      _ = try await environment.service.addTodo(title: "새해", date: jan, categoryId: nil)

      let picker = screens.makePostponeMonth(showing: jan)
      #expect(picker !== screens.month)
      #expect(picker !== screens.makePostponeMonth(showing: jan))
      #expect(picker.year == 2027)
      #expect(picker.month == 1)

      await picker.load()
      #expect(picker.progress(on: jan)?.total == 1)

      // 날짜 고르기에서 달을 넘겨도 사이드바의 달은 그대로다.
      await picker.moveMonth(by: -1)
      #expect(picker.month == 12)
      #expect(screens.month.year == 2026)
      #expect(screens.month.month == 12)
      #expect(screens.month.progress(on: jan) == nil)
    }
  #endif
}
