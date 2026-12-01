#if DEBUG
  import Foundation
  import Testing
  import ThinkTodoCore

  @testable import ThinkTodo

  @Suite struct DemoSeedTests {
    private let today = CalendarDate(year: 2026, month: 12, day: 1)
    private let stamp = Date(timeIntervalSince1970: 1_790_000_000)
    private let seedArguments = ["ThinkTodo", "-seedDemo"]

    /// 달 끝과 앞뒤, 윤달, 다른 요일(2026-12-06은 일요일)을 고루 본다.
    static let todays: [CalendarDate] = [
      CalendarDate(year: 2026, month: 12, day: 1),
      CalendarDate(year: 2026, month: 12, day: 6),
      CalendarDate(year: 2026, month: 12, day: 15),
      CalendarDate(year: 2026, month: 12, day: 31),
      CalendarDate(year: 2026, month: 2, day: 28),
      CalendarDate(year: 2028, month: 2, day: 29),
      CalendarDate(year: 2027, month: 1, day: 1),
    ]

    private func makeStore() -> (store: InMemoryStore, service: TodoService) {
      let store = InMemoryStore()
      return (store, TodoService(store: store))
    }

    private func makeCategory() -> TodoCategory {
      TodoCategory(id: UUID(), name: "공부", color: "#56CCF2", sortOrder: 0, createdAt: stamp, updatedAt: stamp)
    }

    private func makeTodo(deletedAt: Date? = nil) -> Todo {
      Todo(
        id: UUID(), date: today, title: "할 일", memo: nil, categoryId: nil, isDone: false, doneAt: nil,
        sortOrder: 0, routineId: nil, createdAt: stamp, updatedAt: stamp, deletedAt: deletedAt)
    }

    private func makeRoutine() -> Routine {
      Routine(
        id: UUID(), title: "루틴", memo: nil, categoryId: nil, weekdays: [1], startDate: today,
        sortOrder: 0, isActive: true, createdAt: stamp, updatedAt: stamp)
    }

    @Test func isRequestedOnlyWithTheSeedArgument() {
      #expect(DemoSeed.isRequested(in: ["ThinkTodo", "-seedDemo"]))
      #expect(!DemoSeed.isRequested(in: ["ThinkTodo"]))
      #expect(!DemoSeed.isRequested(in: ["ThinkTodo", "-gallery", "colors"]))
      #expect(!DemoSeed.isRequested(in: ["ThinkTodo", "seedDemo"]))
    }

    @Test func shouldSeedOnlyWhenNoCategoryTodoOrRoutineExists() {
      #expect(DemoSeed.shouldSeed(arguments: seedArguments, existing: ChangeSet()))
      #expect(!DemoSeed.shouldSeed(arguments: ["ThinkTodo"], existing: ChangeSet()))
      #expect(!DemoSeed.shouldSeed(arguments: seedArguments, existing: ChangeSet(categories: [makeCategory()])))
      #expect(!DemoSeed.shouldSeed(arguments: seedArguments, existing: ChangeSet(todos: [makeTodo()])))
      #expect(!DemoSeed.shouldSeed(arguments: seedArguments, existing: ChangeSet(routines: [makeRoutine()])))
    }

    /// 지워진 할 일도 서버로 가야 할 기록이라 비어 있지 않은 것으로 센다.
    @Test func shouldSeedTreatsDeletedRecordsAsExisting() {
      let deleted = makeTodo(deletedAt: stamp)
      #expect(!DemoSeed.shouldSeed(arguments: seedArguments, existing: ChangeSet(todos: [deleted])))
    }

    @Test func shouldSeedIsFalseWhenAServerIsConfigured() {
      #expect(!DemoSeed.shouldSeed(arguments: seedArguments, existing: ChangeSet(), hasServer: true))
      #expect(DemoSeed.shouldSeed(arguments: seedArguments, existing: ChangeSet(), hasServer: false))
    }

    @Test func seedIfRequestedWritesNothingWhenAServerIsConfigured() async throws {
      let (store, service) = makeStore()
      let seeded = try await DemoSeed.seedIfRequested(
        arguments: seedArguments, store: store, service: service, today: today, hasServer: true)
      #expect(!seeded)
      #expect(try await store.fetchAll().isEmpty)
    }

    @Test func seedIfRequestedStillSeedsWhenNoServerIsConfigured() async throws {
      let (store, service) = makeStore()
      let seeded = try await DemoSeed.seedIfRequested(
        arguments: seedArguments, store: store, service: service, today: today, hasServer: false)
      #expect(seeded)
      #expect(!(try await store.fetchAll().isEmpty))
    }

    @MainActor
    @Test func isServerConfiguredReadsTheSavedServerAddress() throws {
      let suite = "DemoSeedTests-\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }

      #expect(!DemoSeed.isServerConfigured(defaults: defaults))
      defaults.set("", forKey: AppEnvironment.serverURLKey)
      #expect(!DemoSeed.isServerConfigured(defaults: defaults))
      // 앱은 http·https와 호스트가 없는 값을 서버 주소로 받아들이지 않는다.
      defaults.set("todo.example.com", forKey: AppEnvironment.serverURLKey)
      #expect(!DemoSeed.isServerConfigured(defaults: defaults))
      defaults.set("https://todo.example.com", forKey: AppEnvironment.serverURLKey)
      #expect(DemoSeed.isServerConfigured(defaults: defaults))
      defaults.removeObject(forKey: AppEnvironment.serverURLKey)
      #expect(!DemoSeed.isServerConfigured(defaults: defaults))
    }

    @Test func seedIfRequestedWritesNothingWithoutTheArgument() async throws {
      let (store, service) = makeStore()
      let seeded = try await DemoSeed.seedIfRequested(
        arguments: ["ThinkTodo"], store: store, service: service, today: today)
      #expect(!seeded)
      #expect(try await store.fetchAll().isEmpty)
    }

    @Test func seedIfRequestedFillsAnEmptyStoreOnce() async throws {
      let (store, service) = makeStore()
      let first = try await DemoSeed.seedIfRequested(
        arguments: seedArguments, store: store, service: service, today: today)
      #expect(first)
      let afterFirst = try await store.fetchAll()
      #expect(afterFirst.categories.count == 3)
      #expect(afterFirst.routines.count == 2)

      let second = try await DemoSeed.seedIfRequested(
        arguments: seedArguments, store: store, service: service, today: today)
      #expect(!second)
      #expect(try await store.fetchAll() == afterFirst)
    }

    @Test func seedIfRequestedLeavesAStoreWithDataAlone() async throws {
      let (store, service) = makeStore()
      try await service.save(category: makeCategory())
      let before = try await store.fetchAll()

      let seeded = try await DemoSeed.seedIfRequested(
        arguments: seedArguments, store: store, service: service, today: today)
      #expect(!seeded)
      #expect(try await store.fetchAll() == before)
    }

    @Test func seedBuildsTheTodayScene() async throws {
      let (store, service) = makeStore()
      try await DemoSeed.seed(service: service, today: today)

      let categories = try await service.categories()
      #expect(categories.map(\.name) == ["공부", "운동", "집안일"])
      #expect(categories.map(\.color) == ["#56CCF2", "#6FCF97", "#F2994A"])

      let day = try await service.day(today)
      #expect(day.totalCount == 8)
      #expect(day.doneCount == 2)
      #expect(day.groups.map { $0.category?.name } == ["공부", "운동", "집안일", nil])
      #expect(day.groups.map { $0.todos.count } == [3, 2, 2, 1])
      #expect(day.groups.map { $0.todos.filter(\.isDone).count } == [1, 1, 0, 0])

      let memos = day.groups.flatMap(\.todos).compactMap(\.memo)
      #expect(memos.count == 2)
      #expect(memos.contains("3장 연습문제까지"))
      #expect(memos.contains { $0.count >= 60 })

      // 아침 스트레칭은 매일이라 오늘 후보로 뜨고, 받아들이지 않은 채 남는다. 주간 회고는 일요일만이다.
      #expect(day.candidates.map(\.title) == ["아침 스트레칭"])
      #expect(try await store.fetchAll().todos.allSatisfy { $0.routineId == nil })
      let routines = try await service.routines()
      #expect(routines.first { $0.title == "주간 회고" }?.weekdays == [7])
      #expect(routines.first { $0.title == "주간 회고" }?.categoryId == nil)
      #expect(routines.first { $0.title == "아침 스트레칭" }?.categoryId == categories[1].id)
    }

    @Test func seedSpreadsTodosOverOtherDaysOfThisAndNextMonth() async throws {
      let (store, service) = makeStore()
      try await DemoSeed.seed(service: service, today: today)

      let days = Set(try await store.fetchAll().todos.map(\.date))
      let thisMonth = days.filter { $0.year == today.year && $0.month == today.month && $0 != today }
      let nextMonth = days.filter { $0.year == today.year + 1 && $0.month == 1 }
      #expect(thisMonth.count >= 7)
      #expect((2...3).contains(nextMonth.count))
      // 밀린 일 날짜(11/30, 11/28)는 앞 달이라 이 달에도 다음 달에도 들지 않는다. 따로 센다.
      let overdue = Set(DemoSeed.overdueDays(before: today))
      #expect(overdue.isSubset(of: days))
      #expect(days.count == 1 + thisMonth.count + nextMonth.count + overdue.count)
    }

    @Test func seedAddsOverdueTodos() async throws {
      let (_, service) = makeStore()
      try await DemoSeed.seed(service: service, today: today)

      let unfinished = try await service.pastTodos(before: today).filter { !$0.todo.isDone }
      #expect(unfinished.count >= 2)
      let dates = Set(unfinished.map(\.todo.date))
      #expect(dates.contains(CalendarDate(year: 2026, month: 11, day: 30)))
      #expect(dates.contains(CalendarDate(year: 2026, month: 11, day: 28)))
      // 하나는 메모가 있고, 하나는 미분류다(밀린 일 행과 상세가 두 모양을 다 보이게).
      #expect(unfinished.contains { $0.todo.memo != nil })
      #expect(unfinished.contains { $0.category == nil })
    }

    @Test(arguments: todays)
    func overdueDaysAreBeforeToday(today: CalendarDate) {
      let days = DemoSeed.overdueDays(before: today)
      #expect(days.count == 2)
      #expect(days.allSatisfy { $0 < today && $0 >= today.adding(days: -PastTodos.windowDays) })
    }

    @Test(arguments: todays)
    func otherDaysStayInTheMonthAndSkipToday(today: CalendarDate) {
      let days = DemoSeed.otherDays(inMonthOf: today)
      #expect(days.count >= 7)
      #expect(!days.contains(today))
      #expect(days.allSatisfy { $0.year == today.year && $0.month == today.month })
      #expect(days == Array(Set(days)).sorted())
    }

    @Test(arguments: todays)
    func nextMonthDaysFallInTheFollowingMonth(today: CalendarDate) {
      let firstOfNext = CalendarDate(year: today.year, month: today.month + 1, day: 1)
      let days = DemoSeed.nextMonthDays(after: today)
      #expect((2...3).contains(days.count))
      #expect(days.allSatisfy { $0.year == firstOfNext.year && $0.month == firstOfNext.month })
    }

    @Test(arguments: todays)
    func seedPutsEightTodosOnTodayWhateverTheDate(today: CalendarDate) async throws {
      let (_, service) = makeStore()
      try await DemoSeed.seed(service: service, today: today)

      let day = try await service.day(today)
      #expect(day.totalCount == 8)
      #expect(day.doneCount == 2)
      #expect(day.candidates.map(\.title).contains("아침 스트레칭"))
      #expect(day.candidates.map(\.title).contains("주간 회고") == (today.isoWeekday == 7))
    }
  }
#endif
