import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// `onLocalChange`가 몇 번 불렸는지 센다.
@MainActor
private final class ChangeCounter {
  var count = 0
}

@MainActor
@Suite struct DayViewModelTests {
  private let day = CalendarDate(year: 2026, month: 12, day: 1)
  private let stamp = Date(timeIntervalSince1970: 1_790_000_000)

  /// 테스트 중의 `AppEnvironment`는 메모리 저장소로 조립된다.
  private func makeModel(
    date: CalendarDate? = nil, includesPast: Bool = false, counter: ChangeCounter? = nil
  ) throws -> (model: DayViewModel, service: TodoService) {
    let service = try AppEnvironment(mode: .test).service
    let model = DayViewModel(
      service: service, date: date ?? day, includesPast: includesPast,
      onLocalChange: { counter?.count += 1 })
    return (model, service)
  }

  private func makeCategory(_ name: String, sortOrder: Int = 0) -> TodoCategory {
    TodoCategory(
      id: UUID(), name: name, color: "#F2C94C", sortOrder: sortOrder, createdAt: stamp, updatedAt: stamp)
  }

  /// 매일 반복하는 루틴. `day` 이전에 시작했다.
  private func makeRoutine(_ title: String, memo: String? = nil) -> Routine {
    Routine(
      id: UUID(), title: title, memo: memo, categoryId: nil, weekdays: [1, 2, 3, 4, 5, 6, 7],
      startDate: day, sortOrder: 0, isActive: true, createdAt: stamp, updatedAt: stamp)
  }

  @Test func loadShowsGroupsAndCandidates() async throws {
    let (model, service) = try makeModel()
    let home = makeCategory("집")
    try await service.save(category: home)
    _ = try await service.addTodo(title: "빨래", date: day, categoryId: home.id)
    _ = try await service.addTodo(title: "메일", date: day, categoryId: nil)
    _ = try await service.addTodo(title: "내일 일", date: day.adding(days: 1), categoryId: nil)
    try await service.save(routine: makeRoutine("스트레칭"))

    await model.load()

    #expect(model.snapshot.date == day)
    #expect(model.snapshot.groups.map { $0.category?.name } == ["집", nil])
    #expect(model.snapshot.groups.map { $0.todos.map(\.title) } == [["빨래"], ["메일"]])
    #expect(model.snapshot.candidates.map(\.title) == ["스트레칭"])
    #expect(model.snapshot.totalCount == 2)
    #expect(model.errorMessage == nil)
  }

  @Test func toggleUpdatesSnapshotImmediately() async throws {
    let counter = ChangeCounter()
    let (model, _) = try makeModel(counter: counter)
    await model.load()
    #expect(await model.addTodo(title: "  운동  ", categoryId: nil))
    let added = try #require(model.snapshot.groups.first?.todos.first)
    #expect(added.title == "운동")
    #expect(!added.isDone)

    await model.toggle(added.id)
    let done = try #require(model.snapshot.groups.first?.todos.first)
    #expect(done.isDone)
    #expect(model.snapshot.doneCount == 1)

    await model.toggle(added.id)
    #expect(model.snapshot.doneCount == 0)
    #expect(model.snapshot.totalCount == 1)
    // 추가 1번과 토글 2번. 읽기(load)는 세지 않는다.
    #expect(counter.count == 3)
  }

  @Test func acceptMovesCandidateIntoTodos() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    let routine = makeRoutine("스트레칭", memo: "10분")
    try await service.save(routine: routine)
    await model.load()
    let candidate = try #require(model.snapshot.candidates.first)

    await model.accept(candidate)

    #expect(model.snapshot.candidates.isEmpty)
    let todo = try #require(model.snapshot.groups.first?.todos.first)
    #expect(todo.title == "스트레칭")
    #expect(todo.memo == "10분")
    #expect(todo.routineId == routine.id)
    #expect(counter.count == 1)
  }

  @Test func skipRemovesCandidateWithoutCreatingTodo() async throws {
    let (model, service) = try makeModel()
    try await service.save(routine: makeRoutine("스트레칭"))
    await model.load()
    let candidate = try #require(model.snapshot.candidates.first)

    await model.skip(candidate)

    #expect(model.snapshot.candidates.isEmpty)
    #expect(model.snapshot.totalCount == 0)
    // 건너뛴 것은 그 날짜에만 해당한다.
    await model.select(day.adding(days: 1))
    #expect(model.snapshot.candidates.map(\.title) == ["스트레칭"])
  }

  @Test func changingDateReloads() async throws {
    let (model, service) = try makeModel()
    let tomorrow = day.adding(days: 1)
    _ = try await service.addTodo(title: "오늘 일", date: day, categoryId: nil)
    _ = try await service.addTodo(title: "내일 일", date: tomorrow, categoryId: nil)
    await model.load()
    #expect(model.snapshot.groups.flatMap(\.todos).map(\.title) == ["오늘 일"])

    await model.select(tomorrow)
    #expect(model.date == tomorrow)
    #expect(model.snapshot.date == tomorrow)
    #expect(model.snapshot.groups.flatMap(\.todos).map(\.title) == ["내일 일"])

    await model.moveDay(by: -1)
    #expect(model.date == day)
    #expect(model.snapshot.groups.flatMap(\.todos).map(\.title) == ["오늘 일"])
  }

  @Test func deleteRemovesTodoFromSnapshot() async throws {
    let (model, _) = try makeModel()
    await model.load()
    _ = await model.addTodo(title: "지울 것", categoryId: nil)
    _ = await model.addTodo(title: "남길 것", categoryId: nil)
    let target = try #require(model.snapshot.groups.first?.todos.first { $0.title == "지울 것" })

    await model.delete(target.id)

    #expect(model.snapshot.groups.flatMap(\.todos).map(\.title) == ["남길 것"])
  }

  @Test func moveTodosReordersWithinGroup() async throws {
    let (model, _) = try makeModel()
    await model.load()
    for title in ["가", "나", "다"] { _ = await model.addTodo(title: title, categoryId: nil) }
    #expect(model.snapshot.groups.flatMap(\.todos).map(\.title) == ["가", "나", "다"])

    // "다"를 맨 앞으로.
    await model.moveTodos(categoryId: nil, from: IndexSet(integer: 2), to: 0)
    #expect(model.snapshot.groups.flatMap(\.todos).map(\.title) == ["다", "가", "나"])

    // "다"를 맨 뒤로(SwiftUI의 `to`는 옮기기 전 배열 기준 삽입 위치다).
    await model.moveTodos(categoryId: nil, from: IndexSet(integer: 0), to: 3)
    #expect(model.snapshot.groups.flatMap(\.todos).map(\.title) == ["가", "나", "다"])
  }

  @Test func saveStoresMemoAndCategory() async throws {
    let (model, service) = try makeModel()
    let home = makeCategory("집")
    try await service.save(category: home)
    await model.load()
    _ = await model.addTodo(title: "청소", categoryId: nil)
    let opened = try #require(model.snapshot.groups.first?.todos.first)
    var edited = opened
    edited.memo = "거실부터"
    edited.categoryId = home.id

    #expect(await model.save(from: opened, to: edited))

    let group = try #require(model.snapshot.groups.first)
    #expect(group.category?.id == home.id)
    #expect(group.todos.first?.memo == "거실부터")

    // 비운 메모는 빈 문자열이 아니라 메모 없음으로 저장한다.
    let reopened = try #require(group.todos.first)
    var cleared = reopened
    cleared.memo = ""
    #expect(await model.save(from: reopened, to: cleared))
    #expect(model.snapshot.groups.first?.todos.first?.memo == nil)
  }

  @Test func saveAppliesOnlyTheChangedFieldsToTheCurrentRecord() async throws {
    let (model, service) = try makeModel()
    await model.load()
    _ = await model.addTodo(title: "청소", categoryId: nil)
    let opened = try #require(model.snapshot.groups.first?.todos.first)
    let tomorrow = day.adding(days: 1)

    // 상세 화면을 연 뒤 다른 기기의 완료와 날짜 변경이 동기화로 들어왔다(화면의 사본은 낡았다).
    try await service.toggleDone(opened.id)
    try await service.postpone(opened.id, to: tomorrow)

    var edited = opened
    edited.memo = "거실부터"
    #expect(await model.save(from: opened, to: edited))

    let stored = try #require(try await service.day(tomorrow).groups.first?.todos.first)
    #expect(stored.memo == "거실부터")
    #expect(stored.isDone, "다른 기기의 완료를 되돌리지 않는다")
    #expect(stored.date == tomorrow, "다른 기기의 날짜 변경을 되돌리지 않는다")
    #expect(model.errorMessage == nil)
  }

  @Test func saveWithNothingChangedWritesNothingAndSignalsNothing() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    await model.load()
    _ = await model.addTodo(title: "청소", categoryId: nil)
    let opened = try #require(model.snapshot.groups.first?.todos.first)
    #expect(counter.count == 1)

    #expect(await model.save(from: opened, to: opened))

    #expect(counter.count == 1, "변경 신호도 보내지 않는다")
    #expect(try await service.day(day).groups.first?.todos.first == opened, "updatedAt도 그대로다")

    // 메모를 공백으로 바꿨다 비운 것도 바뀐 것이 아니다(메모 없음으로 저장하는 값과 같다).
    var blank = opened
    blank.memo = "  "
    #expect(await model.save(from: opened, to: blank))
    #expect(counter.count == 1)
  }

  @Test func saveWhenAnotherDeviceAlreadyStoredTheSameValueSignalsNothing() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    await model.load()
    _ = await model.addTodo(title: "청소", categoryId: nil)
    let opened = try #require(model.snapshot.groups.first?.todos.first)
    var other = opened
    other.memo = "거실부터"
    try await service.update(from: opened, to: other)

    #expect(await model.save(from: opened, to: other))

    #expect(counter.count == 1, "저장된 것이 이미 그 값이라 쓰지 않는다")
  }

  @Test func saveOfATodoDeletedMeanwhileDoesNothingQuietly() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    await model.load()
    _ = await model.addTodo(title: "청소", categoryId: nil)
    let opened = try #require(model.snapshot.groups.first?.todos.first)
    try await service.delete(todo: opened.id)

    var edited = opened
    edited.memo = "거실부터"
    _ = await model.save(from: opened, to: edited)

    #expect(model.errorMessage == nil, "다른 기기에서 지운 것은 알리지 않는다")
    #expect(counter.count == 1)
    #expect(model.snapshot.totalCount == 0, "목록은 저장소와 맞춘다")
    #expect(try await service.day(day).totalCount == 0, "되살리지 않는다")
  }

  @Test func savingAVanishedTodoRaisesNoError() async throws {
    let (model, service) = try makeModel()
    await model.load()
    _ = await model.addTodo(title: "청소", categoryId: nil)
    let opened = try #require(model.snapshot.groups.first?.todos.first)
    try await service.delete(todo: opened.id)

    var edited = opened
    edited.memo = "거실부터"
    #expect(await model.save(from: opened, to: edited))

    #expect(model.errorMessage == nil)
    #expect(model.todo(id: opened.id) == nil)
  }

  @Test func memoIsSavedEvenWhenTheTitleIsRejected() async throws {
    let (model, service) = try makeModel()
    await model.load()
    _ = await model.addTodo(title: "청소", categoryId: nil)
    let opened = try #require(model.snapshot.groups.first?.todos.first)

    var badTitle = opened
    badTitle.title = "   "
    badTitle.memo = "거실부터"
    #expect(await model.save(from: opened, to: badTitle) == false)
    #expect(model.errorMessage != nil)

    // 화면은 제목을 되돌려 다시 저장한다.
    model.dismissError()
    var retry = badTitle
    retry.title = opened.title
    #expect(await model.save(from: opened, to: retry))
    let stored = try #require(try await service.day(day).groups.first?.todos.first)
    #expect(stored.title == "청소")
    #expect(stored.memo == "거실부터")
  }

  // MARK: - 동기화가 끝나면 화면을 다시 읽는다

  @Test func screensReloadAfterASyncThatPulled() async throws {
    let environment = try AppEnvironment(mode: .test)
    let service = environment.service
    let day = day
    let connection = FakeSyncConnection()
    let scheduler = SyncScheduler(connection: connection)
    let screens = AppScreens(environment: environment, scheduler: scheduler, now: { day })
    await screens.reloadAll()
    #expect(screens.today.snapshot.totalCount == 0)

    // `RootView`가 거는 것과 같다.
    let listener = Task { await scheduler.forEachFinishedRun { await screens.reloadAll() } }
    await settle()

    // 동기화가 도는 사이 다른 기기의 변경이 저장소에 들어왔다. 화면은 `load()`를 따로 부르지 않는다.
    let category = makeCategory("다른 기기의 카테고리")
    connection.onRun = {
      _ = try? await service.addTodo(title: "다른 기기에서", date: day, categoryId: nil)
      _ = try? await service.save(category: category)
    }
    scheduler.syncNow()
    // 저장소 읽기는 다른 액터에서 돌아 `settle()`만으로는 끝나는 때를 알 수 없다.
    #expect(
      await waitUntil {
        screens.today.snapshot.totalCount == 1 && screens.picked.snapshot.totalCount == 1
          && screens.month.progress(on: day)?.total == 1 && screens.manage.categories.count == 1
      })

    #expect(screens.today.snapshot.groups.flatMap(\.todos).map(\.title) == ["다른 기기에서"])
    #expect(screens.picked.snapshot.groups.flatMap(\.todos).map(\.title) == ["다른 기기에서"])
    #expect(screens.month.progress(on: day)?.total == 1)
    #expect(screens.manage.categories.map(\.name) == ["다른 기기의 카테고리"])
    listener.cancel()
  }

  @Test func coreRejectionOfBlankTitleIsShownNotStored() async throws {
    let counter = ChangeCounter()
    let (model, _) = try makeModel(counter: counter)
    await model.load()

    #expect(await model.addTodo(title: "   ", categoryId: nil) == false)

    #expect(model.errorMessage != nil)
    #expect(model.snapshot.totalCount == 0)
    #expect(counter.count == 0)
    model.dismissError()
    #expect(model.errorMessage == nil)
  }

  @Test func coreRejectionOfTooLongTitleIsShown() async throws {
    let (model, _) = try makeModel()
    await model.load()

    #expect(await model.addTodo(title: String(repeating: "a", count: 201), categoryId: nil) == false)

    #expect(model.errorMessage != nil)
    #expect(model.snapshot.totalCount == 0)
  }

  @Test func rejectedSaveKeepsStoredTodo() async throws {
    let (model, _) = try makeModel()
    await model.load()
    _ = await model.addTodo(title: "원래 제목", categoryId: nil)
    let original = try #require(model.snapshot.groups.first?.todos.first)
    var edited = original
    edited.title = "   "

    #expect(await model.save(from: original, to: edited) == false)

    #expect(model.errorMessage != nil)
    #expect(model.snapshot.groups.first?.todos.first?.title == "원래 제목")
  }

  @Test func postponeMovesTodoToTargetDayAndSignalsChange() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    await model.load()
    _ = await model.addTodo(title: "보고서", categoryId: nil)
    let todo = try #require(model.snapshot.groups.first?.todos.first)
    let tomorrow = day.adding(days: 1)

    #expect(await model.postpone(todo.id, to: tomorrow))

    #expect(model.snapshot.totalCount == 0)  // 이 날에서는 사라진다
    #expect(try await service.day(tomorrow).groups.first?.todos.map(\.title) == ["보고서"])
    #expect(counter.count == 2)  // 추가 1번, 미루기 1번
  }

  @Test func postponeOfMissingTodoIsShownNotSignaled() async throws {
    let counter = ChangeCounter()
    let (model, _) = try makeModel(counter: counter)
    await model.load()

    #expect(await model.postpone(UUID(), to: day.adding(days: 1)) == false)

    #expect(model.errorMessage != nil)
    #expect(counter.count == 0)
  }

  @Test func categoriesIncludeOnesWithoutTodosOnThisDay() async throws {
    let (model, service) = try makeModel()
    try await service.save(category: makeCategory("집", sortOrder: 0))
    try await service.save(category: makeCategory("공부", sortOrder: 1))
    _ = try await service.addTodo(title: "빨래", date: day, categoryId: nil)

    await model.load()

    #expect(model.snapshot.groups.compactMap(\.category).isEmpty)  // 그날 할 일이 있는 카테고리만 묶음이 된다
    #expect(model.categories.map(\.name) == ["집", "공부"])  // 고르는 목록에는 전부 나온다
  }

  // MARK: - 오늘 모델: 지난 할 일과 자리에 남길 행

  private var yesterday: CalendarDate { day.adding(days: -1) }

  @Test func todayModelLoadsPastTodos() async throws {
    let (model, service) = try makeModel(includesPast: true)
    _ = try await service.addTodo(title: "어제 일", date: yesterday, categoryId: nil)
    _ = try await service.addTodo(title: "오늘 일", date: day, categoryId: nil)

    await model.load()

    #expect(model.past.count == 1)
    #expect(model.briefing.overdueCount == 1)
    #expect(model.snapshot.totalCount == 1)
  }

  @Test func modelWithoutPastLoadsNone() async throws {
    let (model, service) = try makeModel(includesPast: false)
    _ = try await service.addTodo(title: "어제 일", date: yesterday, categoryId: nil)
    _ = try await service.addTodo(title: "오늘 일", date: day, categoryId: nil)

    await model.load()

    #expect(model.past.isEmpty)
    #expect(model.briefing.overdueCount == 0)
  }

  @Test func todoByIdFindsPastTodos() async throws {
    let (model, service) = try makeModel(includesPast: true)
    let past = try await service.addTodo(title: "어제 일", date: yesterday, categoryId: nil)
    await model.load()

    #expect(model.todo(id: past.id)?.title == "어제 일")
    #expect(model.todo(id: UUID()) == nil)
  }

  @Test func togglingAPastTodoKeepsItInPlace() async throws {
    let (model, service) = try makeModel(includesPast: true)
    let past = try await service.addTodo(title: "어제 일", date: yesterday, categoryId: nil)
    _ = try await service.addTodo(title: "오늘 일", date: day, categoryId: nil)
    await model.load()
    let doneBefore = model.snapshot.doneCount
    let totalBefore = model.snapshot.totalCount

    await model.toggle(past.id)

    #expect(model.todo(id: past.id)?.isDone == true)
    #expect(model.briefing.overdue.map(\.id) == [past.id])
    #expect(model.briefing.overdueCount == 0)
    // 밀린 일을 끝내도 오늘의 숫자는 그대로다.
    #expect(model.snapshot.doneCount == doneBefore)
    #expect(model.snapshot.totalCount == totalBefore)

    model.settle()
    #expect(model.briefing.overdue.isEmpty)
    #expect(model.todo(id: past.id)?.isDone == true)  // 정리해도 상세가 찾을 수는 있다
  }

  @Test func togglingTwiceLeavesTheRowWhereItWas() async throws {
    let (model, service) = try makeModel(includesPast: true)
    let todo = try await service.addTodo(title: "오늘 일", date: day, categoryId: nil)
    await model.load()

    await model.toggle(todo.id)
    await model.toggle(todo.id)

    #expect(model.kept.isEmpty)
    #expect(model.briefing.remaining.map(\.id) == [todo.id])
    #expect(model.briefing.done.isEmpty)
  }

  @Test func togglingATodayTodoKeepsItInRemainingUntilSettled() async throws {
    let (model, service) = try makeModel(includesPast: true)
    let todo = try await service.addTodo(title: "오늘 일", date: day, categoryId: nil)
    await model.load()

    await model.toggle(todo.id)

    #expect(model.briefing.remaining.map(\.id) == [todo.id])
    #expect(model.briefing.doneCount == 1)
    #expect(model.briefing.remainingCount == 0)

    model.settle()
    #expect(model.briefing.remaining.isEmpty)
    #expect(model.briefing.done.map(\.id) == [todo.id])
  }

  @Test func failedToggleLeavesKeptAlone() async throws {
    let (model, _) = try makeModel(includesPast: true)
    await model.load()

    await model.toggle(UUID())

    #expect(model.errorMessage != nil)
    #expect(model.kept.isEmpty)
  }

  @Test func modelWithoutPastKeepsNothing() async throws {
    let (model, service) = try makeModel(includesPast: false)
    let todo = try await service.addTodo(title: "오늘 일", date: day, categoryId: nil)
    await model.load()

    await model.toggle(todo.id)

    #expect(model.kept.isEmpty)
    #expect(model.snapshot.doneCount == 1)
  }

  @Test func postponingAPastTodoToTodayMovesItToRemaining() async throws {
    let (model, service) = try makeModel(includesPast: true)
    let past = try await service.addTodo(title: "어제 일", date: yesterday, categoryId: nil)
    await model.load()
    #expect(model.past.count == 1)

    #expect(await model.postpone(past.id, to: day))

    #expect(model.past.isEmpty)
    #expect(model.briefing.remaining.map(\.id) == [past.id])
  }

  @Test func selectingANewDayClearsKeptAndMakesYesterdayOverdue() async throws {
    let (model, service) = try makeModel(includesPast: true)
    let notDone = try await service.addTodo(title: "안 끝낸 일", date: day, categoryId: nil)
    let checked = try await service.addTodo(title: "방금 끝낸 일", date: day, categoryId: nil)
    await model.load()
    await model.toggle(checked.id)
    #expect(model.kept == [checked.id])

    // 자정을 넘겨 오늘이 바뀐다.
    await model.select(day.adding(days: 1))

    #expect(model.kept.isEmpty)
    #expect(model.briefing.overdue.map(\.id) == [notDone.id])
  }

  @Test func postponingACheckedPastTodoToTodayDropsItFromKeptAndShowsItAsDone() async throws {
    let (model, service) = try makeModel(includesPast: true)
    let past = try await service.addTodo(title: "어제 일", date: yesterday, categoryId: nil)
    await model.load()
    await model.toggle(past.id)
    #expect(model.kept == [past.id])  // 체크한 밀린 일은 자리에 남아 있다

    #expect(await model.postpone(past.id, to: day))

    // 정리하기 전에 오늘로 옮겨도 "남은 일"에 완료 모양으로 남지 않는다.
    #expect(model.kept.isEmpty)
    #expect(model.briefing.done.map(\.id) == [past.id])
    #expect(model.briefing.remaining.isEmpty)
    #expect(model.briefing.overdue.isEmpty)
  }

  @Test func settlingBetweenAToggleAndItsReloadDoesNotRestoreKept() async throws {
    let (model, service) = try makeModel(includesPast: true)
    let past = try await service.addTodo(title: "어제 일", date: yesterday, categoryId: nil)
    await model.load()
    // 체크 쓰기가 성공한 뒤, 그 결과를 반영하는 읽기가 시작되기 전에 자리를 정리한다(`perform`이 쓰기 직후 변경 신호를 보낸다).
    model.onLocalChange = { [model] in model.settle() }

    await model.toggle(past.id)

    #expect(model.kept.isEmpty)
    #expect(model.briefing.overdue.isEmpty)
    #expect(model.todo(id: past.id)?.isDone == true)
  }

  @Test func detailPostponeOfAPastTodoToTodayClosesTheDetailSource() async throws {
    // 상세는 `todo(id:)`가 nil이 되면 스스로 닫힌다(폰의 `TodoDetailHost`, 맥의 `TodoInspectorContent`).
    // 달력에서 어제를 고른 모델(지난 할 일 읽기 없음)에서 지난 날짜 할 일을 오늘로 미루면 그 모델에서 할 일이 사라져 그 근거가 생긴다.
    let (calendarModel, service) = try makeModel(date: yesterday, includesPast: false)
    let past = try await service.addTodo(title: "어제 일", date: yesterday, categoryId: nil)
    await calendarModel.load()
    #expect(calendarModel.todo(id: past.id) != nil)

    #expect(await calendarModel.postpone(past.id, to: day))

    #expect(calendarModel.todo(id: past.id) == nil)
  }
}
