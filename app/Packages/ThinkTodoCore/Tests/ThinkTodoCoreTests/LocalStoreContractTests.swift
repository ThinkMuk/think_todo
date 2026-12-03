import Foundation
import Testing
import ThinkTodoPersistence

@testable import ThinkTodoCore

// 같은 테스트를 InMemoryStore와 메모리 SwiftDataStore 두 구현에 돌린다(`StoreKind.allCases`).
enum StoreKind: String, CaseIterable, Sendable, CustomTestStringConvertible {
  case inMemory
  case swiftData

  var testDescription: String { rawValue }

  func makeStore() throws -> any LocalStore {
    switch self {
    case .inMemory: InMemoryStore()
    case .swiftData: try SwiftDataStore(url: nil)
    }
  }
}

// 밀리초 단위로 어긋나지 않는 시각. `ContractCoding.truncatedToMillis`가 내는 값과 같은 식으로 만든다.
private func at(_ millis: Int) -> Date {
  Date(timeIntervalSince1970: Double(1_800_000_000_000 + millis) / 1000)
}

private let day = CalendarDate(year: 2026, month: 12, day: 1)

private func uuid(_ n: Int) -> UUID {
  UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", n))!
}

// Foundation(ObjectiveC)에도 `Category`가 있어 타입 위치에서는 모듈 이름을 붙인다.
private func category(_ n: Int, name: String = "c", updatedAt: Date, deletedAt: Date? = nil) -> ThinkTodoCore.Category {
  ThinkTodoCore.Category(
    id: uuid(n), name: name, color: "#F2C94C", sortOrder: n, createdAt: at(0), updatedAt: updatedAt,
    deletedAt: deletedAt)
}

private func todo(_ n: Int, title: String = "t", updatedAt: Date, deletedAt: Date? = nil) -> Todo {
  Todo(
    id: uuid(100 + n), date: day, title: title, memo: nil, categoryId: nil, isDone: false, doneAt: nil,
    sortOrder: n, routineId: nil, createdAt: at(0), updatedAt: updatedAt, deletedAt: deletedAt)
}

// 날짜와 `createdAt`을 정해 만드는 할 일. 읽기 좁히기(`fetchTodos`)의 날짜 거르기와 순서를 볼 때 쓴다.
private func todo(_ n: Int, on date: CalendarDate, createdAt: Date = at(0), deletedAt: Date? = nil) -> Todo {
  Todo(
    id: uuid(100 + n), date: date, title: "t\(n)", memo: nil, categoryId: nil, isDone: false, doneAt: nil,
    sortOrder: n, routineId: nil, createdAt: createdAt, updatedAt: at(10), deletedAt: deletedAt)
}

private func routine(_ n: Int, title: String = "r", updatedAt: Date, deletedAt: Date? = nil) -> Routine {
  Routine(
    id: uuid(200 + n), title: title, memo: nil, categoryId: nil, weekdays: [1, 2, 3], startDate: day,
    sortOrder: n, isActive: true, createdAt: at(0), updatedAt: updatedAt, deletedAt: deletedAt)
}

private func skip(_ n: Int, updatedAt: Date, deletedAt: Date? = nil) -> RoutineSkip {
  RoutineSkip(
    id: uuid(300 + n), routineId: uuid(200 + n), date: day, createdAt: at(0), updatedAt: updatedAt,
    deletedAt: deletedAt)
}

@Suite struct LocalStoreContractTests {
  @Test func bothImplementationsAreExercised() throws {
    #expect(try StoreKind.inMemory.makeStore() is InMemoryStore)
    #expect(try StoreKind.swiftData.makeStore() is SwiftDataStore)
  }

  @Test(arguments: StoreKind.allCases)
  func startsEmpty(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    #expect(try await store.fetchAll().isEmpty)
    #expect(try await store.pending(limit: 100).isEmpty)
    #expect(try await store.lastPulledSeq() == 0)
  }

  @Test(arguments: StoreKind.allCases)
  func saveLocalMarksPending(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let savedCategory = category(1, updatedAt: at(0))
    let savedTodo = todo(1, updatedAt: at(0))
    try await store.saveLocal(ChangeSet(categories: [savedCategory], todos: [savedTodo]))

    let pending = try await store.pending(limit: 100)
    #expect(pending.categories == [savedCategory])
    #expect(pending.todos == [savedTodo])
    #expect(pending.count == 2)
    let all = try await store.fetchAll()
    #expect(all.categories == [savedCategory])
    #expect(all.todos == [savedTodo])
  }

  @Test(arguments: StoreKind.allCases)
  func allRecordTypesRoundTrip(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    // 선택 필드를 채운 것과 비운 것을 모두 넣는다.
    let filledTodo = Todo(
      id: uuid(1), date: day, title: "제목 😀", memo: "메모", categoryId: uuid(9), isDone: true, doneAt: at(7),
      sortOrder: -3, routineId: uuid(8), createdAt: at(1), updatedAt: at(2), deletedAt: nil)
    let emptyTodo = todo(2, updatedAt: at(2))
    let filledRoutine = Routine(
      id: uuid(3), title: "루틴", memo: "메모", categoryId: uuid(9), weekdays: [1, 3, 5, 7], startDate: day,
      sortOrder: 4, isActive: false, createdAt: at(1), updatedAt: at(2), deletedAt: at(5))
    let emptyRoutine = routine(4, updatedAt: at(2))
    let savedSkip = skip(5, updatedAt: at(2))
    let savedCategory = category(6, name: "카테고리", updatedAt: at(2))
    let changes = ChangeSet(
      categories: [savedCategory], todos: [filledTodo, emptyTodo],
      routines: [filledRoutine, emptyRoutine], routineSkips: [savedSkip])
    try await store.saveLocal(changes)

    let all = try await store.fetchAll()
    #expect(all.categories == [savedCategory])
    #expect(Set(all.todos.map(\.id)) == [filledTodo.id, emptyTodo.id])
    #expect(all.todos.first { $0.id == filledTodo.id } == filledTodo)
    #expect(all.todos.first { $0.id == emptyTodo.id } == emptyTodo)
    #expect(all.routines.first { $0.id == filledRoutine.id } == filledRoutine)
    #expect(all.routines.first { $0.id == emptyRoutine.id } == emptyRoutine)
    #expect(all.routineSkips == [savedSkip])
    #expect(all.count == 6)
  }

  @Test(arguments: StoreKind.allCases)
  func pendingRespectsLimitAcrossTypesAndIncludesDeleted(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    try await store.saveLocal(
      ChangeSet(
        categories: [category(1, updatedAt: at(0))],
        todos: [todo(1, updatedAt: at(0)), todo(2, updatedAt: at(0), deletedAt: at(0))],
        routines: [routine(1, updatedAt: at(0))], routineSkips: [skip(1, updatedAt: at(0))]))

    #expect(try await store.pending(limit: 100).count == 5)
    #expect(try await store.pending(limit: 3).count == 3)
    #expect(try await store.pending(limit: 0).isEmpty)
    let tombstones = try await store.pending(limit: 100).todos.filter { $0.deletedAt != nil }
    #expect(tombstones.count == 1)
  }

  @Test(arguments: StoreKind.allCases)
  func pendingBatchesDrainThroughMarkPushed(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let todos = (1...7).map { todo($0, updatedAt: at($0)) }
    try await store.saveLocal(ChangeSet(todos: todos))

    var drained: [UUID] = []
    while true {
      let batch = try await store.pending(limit: 3)
      if batch.isEmpty { break }
      #expect(batch.count <= 3)
      drained += batch.todos.map(\.id)
      try await store.markPushed(batch)
    }
    #expect(Set(drained) == Set(todos.map(\.id)))
    #expect(drained.count == 7)
  }

  @Test(arguments: StoreKind.allCases)
  func markPushedClearsOnlyUnchanged(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let kept = todo(1, title: "unchanged", updatedAt: at(0))
    let edited = todo(2, title: "before", updatedAt: at(0))
    try await store.saveLocal(ChangeSet(todos: [kept, edited]))
    let sent = try await store.pending(limit: 10)

    // push 도중에 edited가 다시 수정됐다.
    let editedAgain = todo(2, title: "after", updatedAt: at(5))
    try await store.saveLocal(ChangeSet(todos: [editedAgain]))
    try await store.markPushed(sent)

    let stillPending = try await store.pending(limit: 10)
    #expect(stillPending.todos == [editedAgain])

    // 새 버전을 보낸 뒤에는 지워진다.
    try await store.markPushed(stillPending)
    #expect(try await store.pending(limit: 10).isEmpty)
    #expect(try await store.fetchAll().todos.first { $0.id == edited.id } == editedAgain)
  }

  @Test(arguments: StoreKind.allCases)
  func markPushedDoesNotClearDeleteDuringPush(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let original = todo(1, updatedAt: at(0))
    try await store.saveLocal(ChangeSet(todos: [original]))
    let sent = try await store.pending(limit: 10)

    var tombstone = original
    tombstone.updatedAt = at(1)
    tombstone.deletedAt = at(1)
    try await store.saveLocal(ChangeSet(todos: [tombstone]))
    try await store.markPushed(sent)

    #expect(try await store.pending(limit: 10).todos == [tombstone])
  }

  @Test(arguments: StoreKind.allCases)
  func markPushedIgnoresUnknownRecords(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    try await store.markPushed(ChangeSet(todos: [todo(1, updatedAt: at(0))]))
    #expect(try await store.fetchAll().isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func mergeRemoteAppliesNewer(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    try await store.saveLocal(ChangeSet(todos: [todo(1, title: "local", updatedAt: at(0))]))
    let remote = todo(1, title: "remote", updatedAt: at(10))

    try await store.mergeRemote(ChangeSet(todos: [remote]))

    #expect(try await store.fetchAll().todos == [remote])
    // 진 로컬 레코드는 미전송 표시도 지운다.
    #expect(try await store.pending(limit: 10).isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func mergeRemoteInsertsUnknownRecordsWithoutPending(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let incoming = ChangeSet(
      categories: [category(1, updatedAt: at(1))], todos: [todo(1, updatedAt: at(1))],
      routines: [routine(1, updatedAt: at(1))], routineSkips: [skip(1, updatedAt: at(1))])

    try await store.mergeRemote(incoming)

    let all = try await store.fetchAll()
    #expect(all.categories == incoming.categories)
    #expect(all.todos == incoming.todos)
    #expect(all.routines == incoming.routines)
    #expect(all.routineSkips == incoming.routineSkips)
    #expect(try await store.pending(limit: 10).isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func mergeRemoteKeepsNewerLocalPending(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let local = todo(1, title: "local", updatedAt: at(10))
    try await store.saveLocal(ChangeSet(todos: [local]))

    try await store.mergeRemote(ChangeSet(todos: [todo(1, title: "older remote", updatedAt: at(5))]))

    #expect(try await store.fetchAll().todos == [local])
    #expect(try await store.pending(limit: 10).todos == [local])
  }

  @Test(arguments: StoreKind.allCases)
  func mergeRemoteIgnoresSameUpdatedAt(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let local = todo(1, title: "local", updatedAt: at(10))
    try await store.saveLocal(ChangeSet(todos: [local]))

    try await store.mergeRemote(ChangeSet(todos: [todo(1, title: "same time remote", updatedAt: at(10))]))

    #expect(try await store.fetchAll().todos == [local])
    #expect(try await store.pending(limit: 10).todos == [local])
  }

  @Test(arguments: StoreKind.allCases)
  func mergeRemoteDeleteWinsOverPendingLocalEdit(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    try await store.saveLocal(ChangeSet(todos: [todo(1, title: "local edit", updatedAt: at(10))]))
    // 늦게 도착한 오래된 삭제도 이긴다(계약 4장 3번: updatedAt을 비교하지 않는다).
    let remoteDelete = todo(1, title: "local edit", updatedAt: at(1), deletedAt: at(1))

    try await store.mergeRemote(ChangeSet(todos: [remoteDelete]))

    #expect(try await store.fetchAll().todos == [remoteDelete])
    #expect(try await store.pending(limit: 10).isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func mergeRemoteNeverRevivesDeleted(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let tombstone = todo(1, title: "gone", updatedAt: at(10), deletedAt: at(10))
    try await store.saveLocal(ChangeSet(todos: [tombstone]))

    // 훨씬 새로운 수신도, 삭제가 아닌 수신도 되살리지 못한다. 아직 보내지 않은 삭제는 계속 미전송이다.
    try await store.mergeRemote(ChangeSet(todos: [todo(1, title: "revived", updatedAt: at(999))]))
    #expect(try await store.fetchAll().todos == [tombstone])
    #expect(try await store.pending(limit: 10).todos == [tombstone])

    // 보낸 뒤에도 마찬가지고, 다른 삭제 수신도 기존 삭제를 바꾸지 못한다(계약 4장 2번).
    try await store.markPushed(ChangeSet(todos: [tombstone]))
    try await store.mergeRemote(ChangeSet(todos: [todo(1, title: "revived", updatedAt: at(2_000))]))
    let otherTombstone = todo(1, title: "other", updatedAt: at(3_000), deletedAt: at(3_000))
    try await store.mergeRemote(ChangeSet(todos: [otherTombstone]))
    #expect(try await store.fetchAll().todos == [tombstone])
    #expect(try await store.pending(limit: 10).isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func mergeRemoteAppliesToEveryRecordType(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    try await store.saveLocal(
      ChangeSet(
        categories: [category(1, name: "old", updatedAt: at(0))],
        routines: [routine(1, title: "old", updatedAt: at(0))],
        routineSkips: [skip(1, updatedAt: at(0))]))
    let newCategory = category(1, name: "new", updatedAt: at(5))
    let newRoutine = routine(1, title: "new", updatedAt: at(5))
    let deletedSkip = skip(1, updatedAt: at(0), deletedAt: at(0))

    try await store.mergeRemote(
      ChangeSet(categories: [newCategory], routines: [newRoutine], routineSkips: [deletedSkip]))

    let all = try await store.fetchAll()
    #expect(all.categories == [newCategory])
    #expect(all.routines == [newRoutine])
    #expect(all.routineSkips == [deletedSkip])
    #expect(try await store.pending(limit: 10).isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func saveLocalNeverRevivesDeleted(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let tombstone = todo(1, title: "gone", updatedAt: at(10), deletedAt: at(10))
    try await store.saveLocal(ChangeSet(todos: [tombstone]))
    try await store.markPushed(ChangeSet(todos: [tombstone]))

    try await store.saveLocal(ChangeSet(todos: [todo(1, title: "revived", updatedAt: at(99))]))

    #expect(try await store.fetchAll().todos == [tombstone])
    #expect(try await store.pending(limit: 10).isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func saveLocalRaisesUpdatedAtAboveStored(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    try await store.saveLocal(ChangeSet(todos: [todo(1, title: "v1", updatedAt: at(10))]))

    // 같은 값, 더 오래된 값은 저장된 값 + 1ms로 올려 저장한다(계약 6장 1번).
    try await store.saveLocal(ChangeSet(todos: [todo(1, title: "v2", updatedAt: at(10))]))
    #expect(try await store.fetchAll().todos == [todo(1, title: "v2", updatedAt: at(11))])
    try await store.saveLocal(ChangeSet(todos: [todo(1, title: "v3", updatedAt: at(3))]))
    #expect(try await store.fetchAll().todos == [todo(1, title: "v3", updatedAt: at(12))])
    // 이미 더 큰 값이면 그대로 둔다.
    try await store.saveLocal(ChangeSet(todos: [todo(1, title: "v4", updatedAt: at(50))]))
    #expect(try await store.fetchAll().todos == [todo(1, title: "v4", updatedAt: at(50))])
  }

  // markPushed와 mergeRemote는 읽고, 비교하고, 쓰는 사이에 다른 저장이 끼어들면 안 된다.
  // 어떤 순서로 실행되어도 결과는 같다: 가장 새로운 로컬 수정(v2)이 남고 미전송이다.
  @Test(arguments: StoreKind.allCases)
  func concurrentMarkPushedAndMergeNeverLoseNewerLocalEdit(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    for round in 0..<30 {
      let base = round * 100
      let v1 = todo(round + 1, title: "v1", updatedAt: at(base))
      let v2 = todo(round + 1, title: "v2", updatedAt: at(base + 20))
      let remote = todo(round + 1, title: "remote", updatedAt: at(base + 10))
      try await store.saveLocal(ChangeSet(todos: [v1]))

      try await withThrowingTaskGroup(of: Void.self) { group in
        group.addTask { try await store.markPushed(ChangeSet(todos: [v1])) }
        group.addTask { try await store.saveLocal(ChangeSet(todos: [v2])) }
        group.addTask { try await store.mergeRemote(ChangeSet(todos: [remote])) }
        try await group.waitForAll()
      }

      #expect(try await store.fetchAll().todos.first { $0.id == v2.id } == v2, "round \(round)")
      #expect(try await store.pending(limit: 1_000).todos.contains(v2), "round \(round)")
    }
  }

  @Test(arguments: StoreKind.allCases)
  func lastPulledSeqPersists(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    #expect(try await store.lastPulledSeq() == 0)
    try await store.setLastPulledSeq(42)
    #expect(try await store.lastPulledSeq() == 42)
    try await store.setLastPulledSeq(5_000_000_000)  // Int32를 넘는 값
    #expect(try await store.lastPulledSeq() == 5_000_000_000)
  }

  @Test(arguments: StoreKind.allCases)
  func lastPulledSeqCanGoBackToZeroWithoutTouchingRecords(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let pendingTodo = todo(1, updatedAt: at(10))
    let pushedTodo = todo(2, updatedAt: at(20))
    try await store.saveLocal(ChangeSet(todos: [pendingTodo, pushedTodo]))
    try await store.markPushed(ChangeSet(todos: [pushedTodo]))
    try await store.setLastPulledSeq(42)

    try await store.setLastPulledSeq(0)

    #expect(try await store.lastPulledSeq() == 0)
    #expect(Set(try await store.fetchAll().todos.map(\.id)) == [pendingTodo.id, pushedTodo.id])
    #expect(try await store.pending(limit: 100).todos.map(\.id) == [pendingTodo.id])
  }
  // MARK: - 좁힌 읽기

  @Test(arguments: StoreKind.allCases)
  func fetchReferenceReturnsEverythingButTodos(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    // 삭제 표시된 것도 들어 있고, `createdAt`이 저장 순서와 다르게 섞여 있다.
    let lateCategory = ThinkTodoCore.Category(
      id: uuid(1), name: "c", color: "#F2C94C", sortOrder: 1, createdAt: at(5), updatedAt: at(1), deletedAt: nil)
    let deletedCategory = category(2, updatedAt: at(2), deletedAt: at(2))
    let lateRoutine = Routine(
      id: uuid(201), title: "r", memo: nil, categoryId: nil, weekdays: [1], startDate: day, sortOrder: 1,
      isActive: true, createdAt: at(7), updatedAt: at(1), deletedAt: nil)
    let deletedRoutine = routine(2, updatedAt: at(2), deletedAt: at(2))
    try await store.saveLocal(
      ChangeSet(
        categories: [lateCategory, deletedCategory], todos: [todo(1, updatedAt: at(1))],
        routines: [lateRoutine, deletedRoutine],
        routineSkips: [skip(2, updatedAt: at(2)), skip(1, updatedAt: at(1), deletedAt: at(1))]))

    let reference = try await store.fetchReference()
    let all = try await store.fetchAll()

    #expect(reference.todos.isEmpty)
    #expect(reference.categories == all.categories)
    #expect(reference.routines == all.routines)
    #expect(reference.routineSkips == all.routineSkips)
    #expect(reference.categories.count == 2)
    #expect(reference.routines.count == 2)
    #expect(reference.routineSkips.count == 2)
    // 순서는 `fetchAll`과 같다: 종류별로 `createdAt`, `id`.
    #expect(reference.categories.map(\.id) == [deletedCategory.id, lateCategory.id])
  }

  @Test(arguments: StoreKind.allCases)
  func fetchReferenceOfEmptyStoreIsEmpty(kind: StoreKind) async throws {
    #expect(try await kind.makeStore().fetchReference().isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func fetchTodosFiltersByDate(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let other = day.adding(days: 1)
    let third = day.adding(days: 2)
    let onDay = todo(1, on: day)
    let onOther = todo(2, on: other)
    let onThird = todo(3, on: third)
    try await store.saveLocal(ChangeSet(todos: [onDay, onOther, onThird]))

    #expect(try await store.fetchTodos(dates: [day], ids: []) == [onDay])
    #expect(try await store.fetchTodos(dates: [day, third], ids: []) == [onDay, onThird])
    #expect(try await store.fetchTodos(dates: [day.adding(days: 9)], ids: []).isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func fetchTodosFiltersById(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let onDay = todo(1, on: day)
    let onOther = todo(2, on: day.adding(days: 1))
    let onThird = todo(3, on: day.adding(days: 2))
    try await store.saveLocal(ChangeSet(todos: [onDay, onOther, onThird]))

    #expect(try await store.fetchTodos(dates: [], ids: [onOther.id]) == [onOther])
    #expect(try await store.fetchTodos(dates: [], ids: [onThird.id, onDay.id]) == [onDay, onThird])
    #expect(try await store.fetchTodos(dates: [], ids: [uuid(999)]).isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func fetchTodosUnionsDatesAndIdsWithoutDuplicates(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let onDay = todo(1, on: day)
    let onOther = todo(2, on: day.adding(days: 1))
    let onThird = todo(3, on: day.adding(days: 2))
    try await store.saveLocal(ChangeSet(todos: [onDay, onOther, onThird]))

    // `onDay`는 날짜와 id 둘 다에 걸리고, `onThird`는 id로만 걸린다. 같은 id를 두 번 적어도 한 번만 나온다.
    let found = try await store.fetchTodos(dates: [day, day], ids: [onDay.id, onThird.id, onThird.id])
    #expect(found == [onDay, onThird])
  }

  @Test(arguments: StoreKind.allCases)
  func fetchTodosWithEmptyInputsReturnsNothing(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    try await store.saveLocal(ChangeSet(todos: [todo(1, on: day), todo(2, on: day.adding(days: 1))]))

    #expect(try await store.fetchTodos(dates: [], ids: []).isEmpty)
  }

  @Test(arguments: StoreKind.allCases)
  func fetchTodosIncludesDeletedRecords(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    let live = todo(1, on: day)
    let deletedOnDay = todo(2, on: day, deletedAt: at(10))
    let deletedElsewhere = todo(3, on: day.adding(days: 5), deletedAt: at(10))
    try await store.saveLocal(ChangeSet(todos: [live, deletedOnDay, deletedElsewhere]))

    #expect(try await store.fetchTodos(dates: [day], ids: []) == [live, deletedOnDay])
    #expect(try await store.fetchTodos(dates: [], ids: [deletedElsewhere.id]) == [deletedElsewhere])
  }

  @Test(arguments: StoreKind.allCases)
  func fetchTodosOrdersLikeFetchAll(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    // `createdAt`이 같으면 id 순, 다르면 `createdAt` 순. 저장 순서와는 상관없다.
    let todos = [
      todo(3, on: day, createdAt: at(5)), todo(9, on: day, createdAt: at(0)),
      todo(1, on: day.adding(days: 1), createdAt: at(5)), todo(4, on: day.adding(days: 2), createdAt: at(2)),
    ]
    try await store.saveLocal(ChangeSet(todos: todos))

    let found = try await store.fetchTodos(dates: [day, day.adding(days: 1), day.adding(days: 2)], ids: [])

    #expect(found == (try await store.fetchAll().todos))
    #expect(found.map(\.id) == [uuid(109), uuid(104), uuid(101), uuid(103)])
  }

  @Test(arguments: StoreKind.allCases)
  func fetchTodosHandlesMoreThanOneBatchOfDatesAndIds(kind: StoreKind) async throws {
    let store = try kind.makeStore()
    // 구현이 SQL 변수 제한 때문에 나눠 읽는 크기(400)를 넘는다. 한 할 일이 다른 묶음에서 날짜로, 또 id로 걸려도 한 번만 나와야 한다.
    let todos = (0..<1000).map { todo($0, on: day.adding(days: $0)) }
    try await store.saveLocal(ChangeSet(todos: todos))

    let dates = (0..<450).map { day.adding(days: $0) }
    let ids = (300..<900).map { uuid(100 + $0) }
    let found = try await store.fetchTodos(dates: dates, ids: ids)

    #expect(found.count == 900)
    #expect(Set(found.map(\.id)) == Set((0..<900).map { uuid(100 + $0) }))
    // 순서는 `fetchAll`을 같은 조건으로 거른 것과 같다.
    let expected = Set((0..<900).map { uuid(100 + $0) })
    #expect(found == (try await store.fetchAll().todos.filter { expected.contains($0.id) }))
  }
}
