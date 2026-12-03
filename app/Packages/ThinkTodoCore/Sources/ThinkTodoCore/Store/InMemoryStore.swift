import Foundation

/// 메모리에만 두는 저장소. 테스트와 SwiftData 구현의 기준 동작이다.
/// actor의 메서드는 `await` 없이 끝까지 실행되므로 각 호출이 통째로(원자적으로) 처리된다.
public actor InMemoryStore: LocalStore {
  private var categories = Table<Category>()
  private var todos = Table<Todo>()
  private var routines = Table<Routine>()
  private var routineSkips = Table<RoutineSkip>()
  private var pulledSeq: Int64 = 0

  public init() {}

  public func fetchAll() -> ChangeSet {
    StoreRules.canonical(
      ChangeSet(
        categories: categories.all, todos: todos.all, routines: routines.all, routineSkips: routineSkips.all))
  }

  public func fetchReference() -> ChangeSet {
    StoreRules.canonical(ChangeSet(categories: categories.all, routines: routines.all, routineSkips: routineSkips.all))
  }

  public func fetchTodos(dates: [CalendarDate], ids: [UUID]) -> [Todo] {
    guard !dates.isEmpty || !ids.isEmpty else { return [] }
    let dateSet = Set(dates)
    let idSet = Set(ids)
    let matched = todos.all.filter { dateSet.contains($0.date) || idSet.contains($0.id) }
    return StoreRules.canonical(ChangeSet(todos: matched)).todos
  }

  public func saveLocal(_ changes: ChangeSet) {
    categories.saveLocal(changes.categories)
    todos.saveLocal(changes.todos)
    routines.saveLocal(changes.routines)
    routineSkips.saveLocal(changes.routineSkips)
  }

  public func pending(limit: Int) -> ChangeSet {
    guard limit > 0 else { return ChangeSet() }
    return StoreRules.oldestPending(
      ChangeSet(
        categories: categories.pending, todos: todos.pending, routines: routines.pending,
        routineSkips: routineSkips.pending),
      limit: limit)
  }

  public func markPushed(_ sent: ChangeSet) {
    categories.markPushed(sent.categories)
    todos.markPushed(sent.todos)
    routines.markPushed(sent.routines)
    routineSkips.markPushed(sent.routineSkips)
  }

  public func mergeRemote(_ changes: ChangeSet) {
    categories.mergeRemote(changes.categories)
    todos.mergeRemote(changes.todos)
    routines.mergeRemote(changes.routines)
    routineSkips.mergeRemote(changes.routineSkips)
  }

  public func lastPulledSeq() -> Int64 { pulledSeq }

  public func setLastPulledSeq(_ seq: Int64) { pulledSeq = seq }
}

/// 한 종류의 레코드와 미전송 표시.
private struct Table<R: SyncRecord> {
  private struct Slot {
    var record: R
    var pending: Bool
  }

  private var slots: [UUID: Slot] = [:]

  var all: [R] { slots.values.map(\.record) }
  var pending: [R] { slots.values.filter(\.pending).map(\.record) }

  mutating func saveLocal(_ incoming: [R]) {
    for record in incoming {
      guard let toStore = StoreRules.localSave(existing: slots[record.id]?.record, incoming: record) else { continue }
      slots[record.id] = Slot(record: toStore, pending: true)
    }
  }

  mutating func markPushed(_ sent: [R]) {
    for record in sent {
      guard var slot = slots[record.id], slot.pending,
        StoreRules.shouldClearPending(sent: record, stored: slot.record)
      else { continue }
      slot.pending = false
      slots[record.id] = slot
    }
  }

  mutating func mergeRemote(_ incoming: [R]) {
    for record in incoming {
      // 이긴 수신은 로컬 레코드를 덮고(미전송 표시도 지운다), 진 수신은 아무것도 바꾸지 않는다.
      guard mergeDecision(existing: slots[record.id]?.record, incoming: record) == .apply else { continue }
      slots[record.id] = Slot(record: record, pending: false)
    }
  }
}
