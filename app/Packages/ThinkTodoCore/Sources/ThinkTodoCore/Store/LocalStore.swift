import Foundation

/// 저장소와 서버가 주고받는 레코드 묶음(계약 5장의 `changes` 모양과 같은 키).
public struct ChangeSet: Codable, Equatable, Sendable {
  public var categories: [Category]
  public var todos: [Todo]
  public var routines: [Routine]
  public var routineSkips: [RoutineSkip]

  public init(
    categories: [Category] = [], todos: [Todo] = [], routines: [Routine] = [], routineSkips: [RoutineSkip] = []
  ) {
    self.categories = categories
    self.todos = todos
    self.routines = routines
    self.routineSkips = routineSkips
  }

  public var isEmpty: Bool { count == 0 }
  public var count: Int { categories.count + todos.count + routines.count + routineSkips.count }
}

/// 기기의 로컬 저장소. 레코드마다 "서버에 아직 안 보냈다"는 미전송 표시를 따로 가진다.
/// 모든 메서드는 하나씩 통째로 실행된다(읽고 비교하고 쓰는 사이에 다른 호출이 끼어들지 않는다).
public protocol LocalStore: Sendable {
  /// 삭제 표시 포함 전부. 순서는 `StoreRules.canonical`을 따른다.
  func fetchAll() async throws -> ChangeSet
  /// 할 일을 뺀 나머지(카테고리, 루틴, 건너뛰기) 전부. `todos`는 빈 배열. 순서 규칙은 `fetchAll`과 같다.
  func fetchReference() async throws -> ChangeSet
  /// `date`가 `dates`에 들거나 `id`가 `ids`에 든 할 일. 삭제 표시된 것도 포함. 순서 규칙은 `fetchAll`과 같다.
  func fetchTodos(dates: [CalendarDate], ids: [UUID]) async throws -> [Todo]
  /// 저장하고 미전송 표시를 단다. 규칙은 `StoreRules.localSave`.
  func saveLocal(_ changes: ChangeSet) async throws
  /// 미전송 레코드를 오래된 것(`updatedAt`)부터 종류와 관계없이 최대 `limit`개. 삭제 표시도 포함한다.
  func pending(limit: Int) async throws -> ChangeSet
  /// 보낸 레코드 중 updatedAt이 그대로인 것만 미전송 표시를 지운다.
  func markPushed(_ sent: ChangeSet) async throws
  /// 계약 4장 규칙으로 병합. 진 로컬 레코드는 미전송 표시도 지운다.
  func mergeRemote(_ changes: ChangeSet) async throws
  func lastPulledSeq() async throws -> Int64
  func setLastPulledSeq(_ seq: Int64) async throws
}

/// 로컬 변경 시각 규칙(계약 6장 1번). 시계를 고정하거나 뒤로 돌려도 `updatedAt`은 항상 커진다.
public enum LocalClock {
  /// `max(now, previous + 1ms)`를 밀리초로 내린 값. `previous`가 없으면 `now`를 내린 값이다.
  public static func bumped(now: Date, after previous: Date?) -> Date {
    let current = ContractCoding.truncatedToMillis(now)
    guard let previous else { return current }
    let next = ContractCoding.truncatedToMillis(ContractCoding.truncatedToMillis(previous).addingTimeInterval(0.001))
    return max(current, next)
  }
}

/// 저장소 구현이 같은 결정을 내리도록 한 곳에 둔 순수 규칙. 구현마다 따로 쓰면 어긋나기 쉽다.
public enum StoreRules {
  /// `saveLocal`이 저장할 레코드. `nil`이면 저장하지 않는다(미전송 표시도 건드리지 않는다).
  /// - 이미 삭제된 로컬 레코드는 어떤 수정으로도 되살리지 않는다.
  /// - `updatedAt`은 저장된 값보다 반드시 커야 하므로 `max(incoming, 저장된 값 + 1ms)`로 올린다.
  public static func localSave<R: SyncRecord>(existing: R?, incoming: R) -> R? {
    if let existing, existing.deletedAt != nil { return nil }
    var record = incoming
    record.updatedAt = LocalClock.bumped(now: incoming.updatedAt, after: existing?.updatedAt)
    return record
  }

  /// `markPushed`가 미전송 표시를 지워도 되는가: 보낸 시점과 `updatedAt`(밀리초)이 같을 때만.
  /// push 도중에 다시 수정되거나 삭제되었다면 `updatedAt`이 달라져 미전송으로 남는다.
  public static func shouldClearPending<R: SyncRecord>(sent: R, stored: R) -> Bool {
    ContractCoding.truncatedToMillis(sent.updatedAt) == ContractCoding.truncatedToMillis(stored.updatedAt)
  }

  /// `fetchAll`의 순서: 종류별로 `createdAt`, `id` 순.
  public static func canonical(_ changes: ChangeSet) -> ChangeSet {
    func ordered<R: SyncRecord>(_ records: [R]) -> [R] {
      records.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }
    return ChangeSet(
      categories: ordered(changes.categories), todos: ordered(changes.todos),
      routines: ordered(changes.routines), routineSkips: ordered(changes.routineSkips))
  }

  /// `pending(limit:)`의 선택과 순서: 종류와 관계없이 `updatedAt`, 종류, `id` 순으로 앞에서 `limit`개.
  /// 반환하는 각 배열도 같은 순서다.
  public static func oldestPending(_ pending: ChangeSet, limit: Int) -> ChangeSet {
    guard limit > 0 else { return ChangeSet() }

    struct Entry {
      let updatedAt: Date
      let rank: Int
      let id: String
      let index: Int
    }
    func entries<R: SyncRecord>(_ records: [R], rank: Int) -> [Entry] {
      records.enumerated().map {
        Entry(updatedAt: ContractCoding.truncatedToMillis($1.updatedAt), rank: rank, id: $1.id.uuidString, index: $0)
      }
    }
    let all =
      entries(pending.categories, rank: 0) + entries(pending.todos, rank: 1)
      + entries(pending.routines, rank: 2) + entries(pending.routineSkips, rank: 3)
    let chosen = all.sorted { ($0.updatedAt, $0.rank, $0.id) < ($1.updatedAt, $1.rank, $1.id) }.prefix(limit)

    var result = ChangeSet()
    for entry in chosen {
      switch entry.rank {
      case 0: result.categories.append(pending.categories[entry.index])
      case 1: result.todos.append(pending.todos[entry.index])
      case 2: result.routines.append(pending.routines[entry.index])
      default: result.routineSkips.append(pending.routineSkips[entry.index])
      }
    }
    return result
  }
}
