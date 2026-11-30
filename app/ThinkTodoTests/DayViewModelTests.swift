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
    date: CalendarDate? = nil, counter: ChangeCounter? = nil
  ) throws -> (model: DayViewModel, service: TodoService) {
    let service = try AppEnvironment(mode: .test).service
    let model = DayViewModel(
      service: service, date: date ?? day,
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
    var edited = try #require(model.snapshot.groups.first?.todos.first)
    edited.memo = "거실부터"
    edited.categoryId = home.id

    #expect(await model.save(edited))

    let group = try #require(model.snapshot.groups.first)
    #expect(group.category?.id == home.id)
    #expect(group.todos.first?.memo == "거실부터")

    // 비운 메모는 빈 문자열이 아니라 메모 없음으로 저장한다.
    var cleared = try #require(group.todos.first)
    cleared.memo = ""
    #expect(await model.save(cleared))
    #expect(model.snapshot.groups.first?.todos.first?.memo == nil)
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
    var edited = try #require(model.snapshot.groups.first?.todos.first)
    edited.title = "   "

    #expect(await model.save(edited) == false)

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
}
