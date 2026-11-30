import Foundation

/// 동기화되는 레코드의 공통 형태(계약 2장). 인코딩은 `ContractCoding`으로 한다.
public protocol SyncRecord: Codable, Equatable, Sendable, Identifiable {
  static var recordType: RecordType { get }
  var id: UUID { get }
  var createdAt: Date { get }
  var updatedAt: Date { get set }
  var deletedAt: Date? { get set }
}

// 각 레코드는 `encode(to:)`를 직접 쓴다. 합성 Codable은 nil 키를 생략하고 UUID를 대문자로 내기 때문이다.
// 디코드는 합성본을 쓴다(없는 선택 필드는 nil로 받는다). weekdays, color, 문자열 길이 같은
// 제약 검증은 서버 몫이라 코어는 디코드에서 거절하지 않는다.

public struct Category: SyncRecord {
  public static let recordType: RecordType = .category

  public let id: UUID
  public var name: String
  public var color: String
  public var sortOrder: Int
  public let createdAt: Date
  public var updatedAt: Date
  public var deletedAt: Date?

  public init(
    id: UUID, name: String, color: String, sortOrder: Int,
    createdAt: Date, updatedAt: Date, deletedAt: Date? = nil
  ) {
    self.id = id
    self.name = name
    self.color = color
    self.sortOrder = sortOrder
    self.createdAt = createdAt
    self.updatedAt = updatedAt
    self.deletedAt = deletedAt
  }

  enum CodingKeys: String, CodingKey {
    case id, name, color, sortOrder, createdAt, updatedAt, deletedAt
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeID(id, forKey: .id)
    try container.encode(name, forKey: .name)
    try container.encode(color, forKey: .color)
    try container.encode(sortOrder, forKey: .sortOrder)
    try container.encode(createdAt, forKey: .createdAt)
    try container.encode(updatedAt, forKey: .updatedAt)
    try container.encode(deletedAt, forKey: .deletedAt)
  }
}

public struct Todo: SyncRecord {
  public static let recordType: RecordType = .todo

  public let id: UUID
  public var date: CalendarDate
  public var title: String
  public var memo: String?
  public var categoryId: UUID?
  public var isDone: Bool
  public var doneAt: Date?
  public var sortOrder: Int
  public var routineId: UUID?
  public let createdAt: Date
  public var updatedAt: Date
  public var deletedAt: Date?

  public init(
    id: UUID, date: CalendarDate, title: String, memo: String?, categoryId: UUID?,
    isDone: Bool, doneAt: Date?, sortOrder: Int, routineId: UUID?,
    createdAt: Date, updatedAt: Date, deletedAt: Date? = nil
  ) {
    self.id = id
    self.date = date
    self.title = title
    self.memo = memo
    self.categoryId = categoryId
    self.isDone = isDone
    self.doneAt = doneAt
    self.sortOrder = sortOrder
    self.routineId = routineId
    self.createdAt = createdAt
    self.updatedAt = updatedAt
    self.deletedAt = deletedAt
  }

  enum CodingKeys: String, CodingKey {
    case id, date, title, memo, categoryId, isDone, doneAt, sortOrder, routineId
    case createdAt, updatedAt, deletedAt
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeID(id, forKey: .id)
    try container.encode(date, forKey: .date)
    try container.encode(title, forKey: .title)
    try container.encode(memo, forKey: .memo)
    try container.encodeOptionalID(categoryId, forKey: .categoryId)
    try container.encode(isDone, forKey: .isDone)
    try container.encode(doneAt, forKey: .doneAt)
    try container.encode(sortOrder, forKey: .sortOrder)
    try container.encodeOptionalID(routineId, forKey: .routineId)
    try container.encode(createdAt, forKey: .createdAt)
    try container.encode(updatedAt, forKey: .updatedAt)
    try container.encode(deletedAt, forKey: .deletedAt)
  }
}

public struct Routine: SyncRecord {
  public static let recordType: RecordType = .routine

  public let id: UUID
  public var title: String
  public var memo: String?
  public var categoryId: UUID?
  /// 1=월 … 7=일(ISO-8601)
  public var weekdays: [Int]
  public var startDate: CalendarDate
  public var sortOrder: Int
  public var isActive: Bool
  public let createdAt: Date
  public var updatedAt: Date
  public var deletedAt: Date?

  public init(
    id: UUID, title: String, memo: String?, categoryId: UUID?, weekdays: [Int],
    startDate: CalendarDate, sortOrder: Int, isActive: Bool,
    createdAt: Date, updatedAt: Date, deletedAt: Date? = nil
  ) {
    self.id = id
    self.title = title
    self.memo = memo
    self.categoryId = categoryId
    self.weekdays = weekdays
    self.startDate = startDate
    self.sortOrder = sortOrder
    self.isActive = isActive
    self.createdAt = createdAt
    self.updatedAt = updatedAt
    self.deletedAt = deletedAt
  }

  enum CodingKeys: String, CodingKey {
    case id, title, memo, categoryId, weekdays, startDate, sortOrder, isActive
    case createdAt, updatedAt, deletedAt
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeID(id, forKey: .id)
    try container.encode(title, forKey: .title)
    try container.encode(memo, forKey: .memo)
    try container.encodeOptionalID(categoryId, forKey: .categoryId)
    try container.encode(weekdays, forKey: .weekdays)
    try container.encode(startDate, forKey: .startDate)
    try container.encode(sortOrder, forKey: .sortOrder)
    try container.encode(isActive, forKey: .isActive)
    try container.encode(createdAt, forKey: .createdAt)
    try container.encode(updatedAt, forKey: .updatedAt)
    try container.encode(deletedAt, forKey: .deletedAt)
  }
}

public struct RoutineSkip: SyncRecord {
  public static let recordType: RecordType = .routineSkip

  public let id: UUID
  public var routineId: UUID
  public var date: CalendarDate
  public let createdAt: Date
  public var updatedAt: Date
  public var deletedAt: Date?

  public init(
    id: UUID, routineId: UUID, date: CalendarDate,
    createdAt: Date, updatedAt: Date, deletedAt: Date? = nil
  ) {
    self.id = id
    self.routineId = routineId
    self.date = date
    self.createdAt = createdAt
    self.updatedAt = updatedAt
    self.deletedAt = deletedAt
  }

  enum CodingKeys: String, CodingKey {
    case id, routineId, date, createdAt, updatedAt, deletedAt
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encodeID(id, forKey: .id)
    try container.encodeID(routineId, forKey: .routineId)
    try container.encode(date, forKey: .date)
    try container.encode(createdAt, forKey: .createdAt)
    try container.encode(updatedAt, forKey: .updatedAt)
    try container.encode(deletedAt, forKey: .deletedAt)
  }
}
