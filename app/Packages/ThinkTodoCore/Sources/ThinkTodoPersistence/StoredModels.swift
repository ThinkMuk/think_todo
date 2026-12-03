import Foundation
import SwiftData
import ThinkTodoCore

// 이 파일의 타입은 모듈 밖으로 나가지 않는다. 레코드 필드를 그대로 저장하고 `pending`(미전송 표시)만 더한다.
// `Category`는 Foundation(ObjectiveC)에도 있어 타입 위치에서는 모듈 이름을 붙인다.
// 이름 `recordID`는 SwiftData가 모델에 붙이는 `Identifiable.id`와 겹치지 않게 한 것이다.

/// 저장된 값이 레코드로 바뀌지 않는다(저장 파일이 손상되었거나 다른 버전이 쓴 값이다).
public enum SwiftDataStoreError: Error, Equatable, Sendable {
  case corruptRecord
}

/// 종류마다 다른 모델을 같은 알고리즘으로 다루기 위한 공통 모양.
protocol StoredRecord: PersistentModel {
  associatedtype Record: SyncRecord

  var recordID: UUID { get }
  var pending: Bool { get set }

  init(_ record: Record, pending: Bool)
  func makeRecord() throws -> Record
  /// 레코드의 모든 필드를 덮어쓴다. `pending`은 건드리지 않는다.
  func overwrite(with record: Record)

  static func fetchDescriptor(ids: [UUID]) -> FetchDescriptor<Self>
  static func pendingDescriptor() -> FetchDescriptor<Self>
}

@Model
final class StoredCategory: StoredRecord {
  @Attribute(.unique) var recordID: UUID
  var name: String
  var color: String
  var sortOrder: Int
  var createdAt: Date
  var updatedAt: Date
  var deletedAt: Date?
  var pending: Bool

  init(_ record: ThinkTodoCore.Category, pending: Bool) {
    recordID = record.id
    name = record.name
    color = record.color
    sortOrder = record.sortOrder
    createdAt = record.createdAt
    updatedAt = record.updatedAt
    deletedAt = record.deletedAt
    self.pending = pending
  }

  func makeRecord() throws -> ThinkTodoCore.Category {
    ThinkTodoCore.Category(
      id: recordID, name: name, color: color, sortOrder: sortOrder, createdAt: createdAt, updatedAt: updatedAt,
      deletedAt: deletedAt)
  }

  func overwrite(with record: ThinkTodoCore.Category) {
    name = record.name
    color = record.color
    sortOrder = record.sortOrder
    createdAt = record.createdAt
    updatedAt = record.updatedAt
    deletedAt = record.deletedAt
  }

  static func fetchDescriptor(ids: [UUID]) -> FetchDescriptor<StoredCategory> {
    FetchDescriptor(predicate: #Predicate<StoredCategory> { ids.contains($0.recordID) })
  }

  static func pendingDescriptor() -> FetchDescriptor<StoredCategory> {
    FetchDescriptor(predicate: #Predicate<StoredCategory> { $0.pending })
  }
}

@Model
final class StoredTodo: StoredRecord {
  @Attribute(.unique) var recordID: UUID
  /// `CalendarDate.string`(`YYYY-MM-DD`)
  var date: String
  var title: String
  var memo: String?
  var categoryId: UUID?
  var isDone: Bool
  var doneAt: Date?
  var sortOrder: Int
  var routineId: UUID?
  var createdAt: Date
  var updatedAt: Date
  var deletedAt: Date?
  var pending: Bool

  init(_ record: Todo, pending: Bool) {
    recordID = record.id
    date = record.date.string
    title = record.title
    memo = record.memo
    categoryId = record.categoryId
    isDone = record.isDone
    doneAt = record.doneAt
    sortOrder = record.sortOrder
    routineId = record.routineId
    createdAt = record.createdAt
    updatedAt = record.updatedAt
    deletedAt = record.deletedAt
    self.pending = pending
  }

  func makeRecord() throws -> Todo {
    guard let date = CalendarDate(date) else { throw SwiftDataStoreError.corruptRecord }
    return Todo(
      id: recordID, date: date, title: title, memo: memo, categoryId: categoryId, isDone: isDone, doneAt: doneAt,
      sortOrder: sortOrder, routineId: routineId, createdAt: createdAt, updatedAt: updatedAt, deletedAt: deletedAt)
  }

  func overwrite(with record: Todo) {
    date = record.date.string
    title = record.title
    memo = record.memo
    categoryId = record.categoryId
    isDone = record.isDone
    doneAt = record.doneAt
    sortOrder = record.sortOrder
    routineId = record.routineId
    createdAt = record.createdAt
    updatedAt = record.updatedAt
    deletedAt = record.deletedAt
  }

  static func fetchDescriptor(ids: [UUID]) -> FetchDescriptor<StoredTodo> {
    FetchDescriptor(predicate: #Predicate<StoredTodo> { ids.contains($0.recordID) })
  }

  /// 날짜가 `dates`에 들거나(`YYYY-MM-DD` 글자) id가 `ids`에 드는 할 일. 거르기는 SQL이 한다.
  static func fetchDescriptor(dates: [String], ids: [UUID]) -> FetchDescriptor<StoredTodo> {
    FetchDescriptor(predicate: #Predicate<StoredTodo> { dates.contains($0.date) || ids.contains($0.recordID) })
  }

  static func pendingDescriptor() -> FetchDescriptor<StoredTodo> {
    FetchDescriptor(predicate: #Predicate<StoredTodo> { $0.pending })
  }
}

@Model
final class StoredRoutine: StoredRecord {
  @Attribute(.unique) var recordID: UUID
  var title: String
  var memo: String?
  var categoryId: UUID?
  var weekdays: [Int]
  /// `CalendarDate.string`(`YYYY-MM-DD`)
  var startDate: String
  var sortOrder: Int
  var isActive: Bool
  var createdAt: Date
  var updatedAt: Date
  var deletedAt: Date?
  var pending: Bool

  init(_ record: Routine, pending: Bool) {
    recordID = record.id
    title = record.title
    memo = record.memo
    categoryId = record.categoryId
    weekdays = record.weekdays
    startDate = record.startDate.string
    sortOrder = record.sortOrder
    isActive = record.isActive
    createdAt = record.createdAt
    updatedAt = record.updatedAt
    deletedAt = record.deletedAt
    self.pending = pending
  }

  func makeRecord() throws -> Routine {
    guard let startDate = CalendarDate(startDate) else { throw SwiftDataStoreError.corruptRecord }
    return Routine(
      id: recordID, title: title, memo: memo, categoryId: categoryId, weekdays: weekdays, startDate: startDate,
      sortOrder: sortOrder, isActive: isActive, createdAt: createdAt, updatedAt: updatedAt, deletedAt: deletedAt)
  }

  func overwrite(with record: Routine) {
    title = record.title
    memo = record.memo
    categoryId = record.categoryId
    weekdays = record.weekdays
    startDate = record.startDate.string
    sortOrder = record.sortOrder
    isActive = record.isActive
    createdAt = record.createdAt
    updatedAt = record.updatedAt
    deletedAt = record.deletedAt
  }

  static func fetchDescriptor(ids: [UUID]) -> FetchDescriptor<StoredRoutine> {
    FetchDescriptor(predicate: #Predicate<StoredRoutine> { ids.contains($0.recordID) })
  }

  static func pendingDescriptor() -> FetchDescriptor<StoredRoutine> {
    FetchDescriptor(predicate: #Predicate<StoredRoutine> { $0.pending })
  }
}

@Model
final class StoredRoutineSkip: StoredRecord {
  @Attribute(.unique) var recordID: UUID
  var routineId: UUID
  /// `CalendarDate.string`(`YYYY-MM-DD`)
  var date: String
  var createdAt: Date
  var updatedAt: Date
  var deletedAt: Date?
  var pending: Bool

  init(_ record: RoutineSkip, pending: Bool) {
    recordID = record.id
    routineId = record.routineId
    date = record.date.string
    createdAt = record.createdAt
    updatedAt = record.updatedAt
    deletedAt = record.deletedAt
    self.pending = pending
  }

  func makeRecord() throws -> RoutineSkip {
    guard let date = CalendarDate(date) else { throw SwiftDataStoreError.corruptRecord }
    return RoutineSkip(
      id: recordID, routineId: routineId, date: date, createdAt: createdAt, updatedAt: updatedAt,
      deletedAt: deletedAt)
  }

  func overwrite(with record: RoutineSkip) {
    routineId = record.routineId
    date = record.date.string
    createdAt = record.createdAt
    updatedAt = record.updatedAt
    deletedAt = record.deletedAt
  }

  static func fetchDescriptor(ids: [UUID]) -> FetchDescriptor<StoredRoutineSkip> {
    FetchDescriptor(predicate: #Predicate<StoredRoutineSkip> { ids.contains($0.recordID) })
  }

  static func pendingDescriptor() -> FetchDescriptor<StoredRoutineSkip> {
    FetchDescriptor(predicate: #Predicate<StoredRoutineSkip> { $0.pending })
  }
}

/// 동기화 상태. 행은 하나뿐이고, 처음 `setLastPulledSeq`를 부를 때 생긴다.
@Model
final class StoredSyncState {
  var lastPulledSeq: Int64

  init(lastPulledSeq: Int64) {
    self.lastPulledSeq = lastPulledSeq
  }
}
