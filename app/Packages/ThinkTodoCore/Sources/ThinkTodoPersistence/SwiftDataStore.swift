import Foundation
import SwiftData
import ThinkTodoCore
import os

/// SwiftData로 저장하는 `LocalStore`. 규칙(저장 보호, 병합, 미전송 해제)은 `InMemoryStore`와 같은
/// `StoreRules`/`mergeDecision`을 쓴다.
///
/// `Sendable`인 이유: 가진 것이 `Backend` actor 하나뿐이고(`@unchecked`를 쓰지 않는다), `ModelContainer`와
/// `ModelContext`(Sendable이 아니다)는 그 actor 안에서만 쓴다. actor의 메서드는 `await` 없이 끝까지 실행되어
/// 읽고, 비교하고, 쓰는 사이에 다른 호출이 끼어들지 않는다(`markPushed`, `mergeRemote`의 원자성).
/// 이 원자성은 한 `SwiftDataStore` 인스턴스 안에서만 보장된다. 같은 파일을 여러 인스턴스나 프로세스가
/// 열면 서로의 쓰기를 가로막지 못한다. iOS에서는 앱과 위젯 확장이 같은 파일을 각자 프로세스에서 연다.
/// 한 프로세스 안에서 컨테이너 둘을 열어 본 범위에서는 다른 인스턴스의 쓰기가 다음 읽기에 보였다(`fetch`가
/// 컨텍스트에 있는 객체도 파일의 값으로 갱신했다. `SwiftDataStoreTests`의 "다른 인스턴스" 테스트).
/// 실제 두 프로세스에서는 확인하지 못했다. 읽고 쓰는 사이에 끼어든 변경은 `markPushed`의 `updatedAt` 비교가
/// 미전송으로 남긴다.
///
/// 읽을 수 없는 레코드(`SwiftDataStoreError.corruptRecord`: 손상된 값, 계약 범위 밖의 날짜)가 하나 있어도
/// `fetchAll`/`pending`은 실패하지 않는다. 그 레코드만 빼고 돌려주고 로그를 남기며, 어떤 레코드인지는
/// `unreadableRecordIDs()`로 볼 수 있다. 읽을 수 없는 레코드와 같은 id를 쓰는 쓰기(`saveLocal`, `markPushed`,
/// `mergeRemote`)는 여전히 `corruptRecord`로 실패한다.
public final class SwiftDataStore: LocalStore {
  private let backend: Backend

  /// - Parameter url: 저장 파일 경로. `nil`이면 메모리에만 두고(인스턴스마다 따로) 파일을 만들지 않는다.
  ///   상위 폴더가 없으면 만든다.
  public init(url: URL?) throws {
    let schema = Schema([
      StoredCategory.self, StoredTodo.self, StoredRoutine.self, StoredRoutineSkip.self, StoredSyncState.self,
    ])
    // iCloud 동기화는 쓰지 않는다. 기본값(.automatic)은 앱에 iCloud 권한이 있으면 CloudKit을 켠다.
    let configuration: ModelConfiguration
    if let url {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      configuration = ModelConfiguration(schema: schema, url: url, allowsSave: true, cloudKitDatabase: .none)
    } else {
      configuration = ModelConfiguration(
        UUID().uuidString, schema: schema, isStoredInMemoryOnly: true, allowsSave: true, cloudKitDatabase: .none)
    }
    backend = Backend(container: try ModelContainer(for: schema, configurations: [configuration]))
  }

  public func fetchAll() async throws -> ChangeSet { try await backend.fetchAll() }
  public func fetchReference() async throws -> ChangeSet { try await backend.fetchReference() }
  public func fetchTodos(dates: [CalendarDate], ids: [UUID]) async throws -> [Todo] {
    try await backend.fetchTodos(dates: dates, ids: ids)
  }
  public func saveLocal(_ changes: ChangeSet) async throws { try await backend.saveLocal(changes) }
  public func pending(limit: Int) async throws -> ChangeSet { try await backend.pending(limit: limit) }
  public func markPushed(_ sent: ChangeSet) async throws { try await backend.markPushed(sent) }
  public func mergeRemote(_ changes: ChangeSet) async throws { try await backend.mergeRemote(changes) }
  public func lastPulledSeq() async throws -> Int64 { try await backend.lastPulledSeq() }
  public func setLastPulledSeq(_ seq: Int64) async throws { try await backend.setLastPulledSeq(seq) }

  /// 저장돼 있지만 읽을 수 없어 `fetchAll`/`pending`에서 빠지는 레코드의 id(`uuidString` 순서).
  public func unreadableRecordIDs() async throws -> [UUID] { try await backend.unreadableRecordIDs() }
}

/// `ModelActor`로 만들어 `ModelContext`를 만든 실행자(executor) 위에서만 쓴다(SwiftData가 정한 방식).
private actor Backend: ModelActor {
  /// SQLite의 변수 개수 제한(오래된 버전은 999)을 넘지 않게 id 조회를 이 크기로 나눈다.
  private static let idBatchSize = 400
  private static let logger = Logger(subsystem: "ThinkTodoPersistence", category: "SwiftDataStore")

  /// 이미 로그를 남긴 읽을 수 없는 레코드. 읽을 때마다 같은 줄이 쌓이지 않게 한다.
  private var reportedUnreadableIDs: Set<UUID> = []

  nonisolated let modelContainer: ModelContainer
  nonisolated let modelExecutor: any ModelExecutor

  init(container: ModelContainer) {
    let context = ModelContext(container)
    context.autosaveEnabled = false  // 저장 시점은 `transaction`이 정한다
    modelContainer = container
    modelExecutor = DefaultSerialModelExecutor(modelContext: context)
  }

  func fetchAll() throws -> ChangeSet {
    StoreRules.canonical(
      ChangeSet(
        categories: try records(StoredCategory.self, matching: FetchDescriptor()),
        todos: try records(StoredTodo.self, matching: FetchDescriptor()),
        routines: try records(StoredRoutine.self, matching: FetchDescriptor()),
        routineSkips: try records(StoredRoutineSkip.self, matching: FetchDescriptor())))
  }

  func fetchReference() throws -> ChangeSet {
    StoreRules.canonical(
      ChangeSet(
        categories: try records(StoredCategory.self, matching: FetchDescriptor()),
        routines: try records(StoredRoutine.self, matching: FetchDescriptor()),
        routineSkips: try records(StoredRoutineSkip.self, matching: FetchDescriptor())))
  }

  /// 날짜와 id를 `idBatchSize`개씩 나눠 읽는다(SQL 변수 제한). 한 묶음의 변수는 둘을 합쳐도 제한 안이다.
  /// 같은 할 일이 한 묶음은 날짜로, 다른 묶음은 id로 걸릴 수 있어 id로 한 번 더 걸러 낸다.
  func fetchTodos(dates: [CalendarDate], ids: [UUID]) throws -> [Todo] {
    let dateStrings = Array(Set(dates.map(\.string)))
    let uniqueIDs = Array(Set(ids))
    var found: [UUID: Todo] = [:]
    var start = 0
    while start < dateStrings.count || start < uniqueIDs.count {
      let end = start + Self.idBatchSize
      let descriptor = StoredTodo.fetchDescriptor(
        dates: Self.slice(dateStrings, start, end), ids: Self.slice(uniqueIDs, start, end))
      for todo in try records(StoredTodo.self, matching: descriptor) { found[todo.id] = todo }
      start = end
    }
    return StoreRules.canonical(ChangeSet(todos: Array(found.values))).todos
  }

  private static func slice<T>(_ items: [T], _ start: Int, _ end: Int) -> [T] {
    start < items.count ? Array(items[start..<min(end, items.count)]) : []
  }

  func saveLocal(_ changes: ChangeSet) throws {
    try transaction {
      try applyLocal(changes.categories, as: StoredCategory.self)
      try applyLocal(changes.todos, as: StoredTodo.self)
      try applyLocal(changes.routines, as: StoredRoutine.self)
      try applyLocal(changes.routineSkips, as: StoredRoutineSkip.self)
    }
  }

  func pending(limit: Int) throws -> ChangeSet {
    guard limit > 0 else { return ChangeSet() }
    return StoreRules.oldestPending(
      ChangeSet(
        categories: try records(StoredCategory.self, matching: StoredCategory.pendingDescriptor()),
        todos: try records(StoredTodo.self, matching: StoredTodo.pendingDescriptor()),
        routines: try records(StoredRoutine.self, matching: StoredRoutine.pendingDescriptor()),
        routineSkips: try records(StoredRoutineSkip.self, matching: StoredRoutineSkip.pendingDescriptor())),
      limit: limit)
  }

  func markPushed(_ sent: ChangeSet) throws {
    try transaction {
      try clearPending(sent.categories, as: StoredCategory.self)
      try clearPending(sent.todos, as: StoredTodo.self)
      try clearPending(sent.routines, as: StoredRoutine.self)
      try clearPending(sent.routineSkips, as: StoredRoutineSkip.self)
    }
  }

  func mergeRemote(_ changes: ChangeSet) throws {
    try transaction {
      try applyRemote(changes.categories, as: StoredCategory.self)
      try applyRemote(changes.todos, as: StoredTodo.self)
      try applyRemote(changes.routines, as: StoredRoutine.self)
      try applyRemote(changes.routineSkips, as: StoredRoutineSkip.self)
    }
  }

  func unreadableRecordIDs() throws -> [UUID] {
    var ids: [UUID] = []
    ids += try unreadable(StoredCategory.self)
    ids += try unreadable(StoredTodo.self)
    ids += try unreadable(StoredRoutine.self)
    ids += try unreadable(StoredRoutineSkip.self)
    return ids.sorted { $0.uuidString < $1.uuidString }
  }

  func lastPulledSeq() throws -> Int64 {
    try modelContext.fetch(FetchDescriptor<StoredSyncState>()).first?.lastPulledSeq ?? 0
  }

  func setLastPulledSeq(_ seq: Int64) throws {
    try transaction {
      if let state = try modelContext.fetch(FetchDescriptor<StoredSyncState>()).first {
        state.lastPulledSeq = seq
      } else {
        modelContext.insert(StoredSyncState(lastPulledSeq: seq))
      }
    }
  }

  // MARK: - 규칙 적용

  private func applyLocal<S: StoredRecord>(_ incoming: [S.Record], as type: S.Type) throws {
    var models = try load(type, ids: incoming.map(\.id))
    for record in incoming {
      let existing = try models[record.id]?.makeRecord()
      guard let toStore = StoreRules.localSave(existing: existing, incoming: record) else { continue }
      if let model = models[record.id] {
        model.overwrite(with: toStore)
        model.pending = true
      } else {
        let model = S(toStore, pending: true)
        modelContext.insert(model)
        models[record.id] = model
      }
    }
  }

  private func clearPending<S: StoredRecord>(_ sent: [S.Record], as type: S.Type) throws {
    let models = try load(type, ids: sent.map(\.id))
    for record in sent {
      guard let model = models[record.id], model.pending,
        StoreRules.shouldClearPending(sent: record, stored: try model.makeRecord())
      else { continue }
      model.pending = false
    }
  }

  private func applyRemote<S: StoredRecord>(_ incoming: [S.Record], as type: S.Type) throws {
    var models = try load(type, ids: incoming.map(\.id))
    for record in incoming {
      let existing = try models[record.id]?.makeRecord()
      // 이긴 수신은 로컬 레코드를 덮고(미전송 표시도 지운다), 진 수신은 아무것도 바꾸지 않는다.
      guard mergeDecision(existing: existing, incoming: record) == .apply else { continue }
      if let model = models[record.id] {
        model.overwrite(with: record)
        model.pending = false
      } else {
        let model = S(record, pending: false)
        modelContext.insert(model)
        models[record.id] = model
      }
    }
  }

  // MARK: - 읽기, 쓰기

  /// 읽을 수 없는 레코드는 건너뛴다. 레코드 하나 때문에 읽기 전체가 실패하면 화면도 동기화도 그 뒤로 멈춘다.
  private func records<S: StoredRecord>(_ type: S.Type, matching descriptor: FetchDescriptor<S>) throws -> [S.Record] {
    var result: [S.Record] = []
    for model in try modelContext.fetch(descriptor) {
      do {
        result.append(try model.makeRecord())
      } catch SwiftDataStoreError.corruptRecord {
        reportUnreadable(model)
      }
    }
    return result
  }

  private func unreadable<S: StoredRecord>(_ type: S.Type) throws -> [UUID] {
    var ids: [UUID] = []
    for model in try modelContext.fetch(FetchDescriptor<S>()) {
      do {
        _ = try model.makeRecord()
      } catch SwiftDataStoreError.corruptRecord {
        ids.append(model.recordID)
      }
    }
    return ids
  }

  /// 종류와 id만 남긴다(제목 같은 사용자 내용은 로그에 쓰지 않는다).
  private func reportUnreadable<S: StoredRecord>(_ model: S) {
    guard reportedUnreadableIDs.insert(model.recordID).inserted else { return }
    let kind = String(describing: S.self)
    Self.logger.error("읽을 수 없는 레코드를 건너뛴다: \(kind, privacy: .public) \(model.recordID.uuidString, privacy: .public)")
  }

  private func load<S: StoredRecord>(_ type: S.Type, ids: [UUID]) throws -> [UUID: S] {
    var found: [UUID: S] = [:]
    var start = 0
    while start < ids.count {
      let end = min(start + Self.idBatchSize, ids.count)
      for model in try modelContext.fetch(S.fetchDescriptor(ids: Array(ids[start..<end]))) {
        found[model.recordID] = model
      }
      start = end
    }
    return found
  }

  /// 호출 하나의 변경을 한꺼번에 저장한다. 실패하면 되돌려 저장 안 된 변경이 다음 호출에 남지 않게 한다.
  private func transaction(_ body: () throws -> Void) throws {
    do {
      try body()
      if modelContext.hasChanges { try modelContext.save() }
    } catch {
      modelContext.rollback()
      throw error
    }
  }
}
