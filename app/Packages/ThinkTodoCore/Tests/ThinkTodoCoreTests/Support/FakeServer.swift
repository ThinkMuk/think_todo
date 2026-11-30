import Foundation

@testable import ThinkTodoCore

/// 계약 4·5장을 메모리에서 그대로 따르는 테스트용 서버.
///
/// 병합 표 다섯 줄은 코어의 `mergeDecision`을 부르지 않고 여기서 따로 쓴다(엔진 테스트의 기준이 되려면
/// 테스트 대상과 같은 코드를 쓰면 안 된다). 변경 번호(`serverSeq`)는 APPLIED일 때만 하나씩 올라가는 전역 카운터이고,
/// 레코드는 가장 최근에 적용된 번호 하나만 가진다.
actor FakeServer: SyncAPI {
  struct PullCall: Equatable, Sendable {
    let since: Int64
    let limit: Int
  }

  /// 계약 5장: push 한 번에 보낼 수 있는 레코드 합계.
  static let maxPushRecords = 500
  /// 계약 5장: pull `limit` 최대.
  static let maxPullLimit = 1000

  private var categories = ServerTable<ThinkTodoCore.Category>()
  private var todos = ServerTable<Todo>()
  private var routines = ServerTable<Routine>()
  private var routineSkips = ServerTable<RoutineSkip>()

  /// 서버의 최신 변경 번호.
  private(set) var serverSeq: Int64 = 0
  /// 받은 push 요청(실패하게 한 것도 포함).
  private(set) var pushLog: [ChangeSet] = []
  /// 받은 pull 요청(실패하게 한 것도 포함).
  private(set) var pullLog: [PullCall] = []

  private var nextPushFailure: (error: any Error, afterApplying: Bool)?
  private var persistentPushFailure: (any Error)?
  private var pullPagesBeforeFailure: (remaining: Int, error: any Error)?
  private var nextPushHook: (@Sendable (ChangeSet) async -> Void)?

  init() {}

  // MARK: - 실패 주입

  /// 다음 push 한 번을 `error`로 실패시킨다. `afterApplying`이면 서버가 먼저 적용하고 응답만 잃는다.
  func failNextPush(_ error: any Error = APIError.offline, afterApplying: Bool = false) {
    nextPushFailure = (error, afterApplying)
  }

  /// 이후의 모든 push를 `error`로 실패시킨다(아무것도 적용하지 않는다). 서버가 어떤 레코드를 계속 400으로
  /// 거절하는 경우를 흉내 낸다. `stopFailingPushes()`로 푼다. `failNextPush`가 먼저 쓰인다.
  func failEveryPush(_ error: any Error = APIError.server(status: 400)) {
    persistentPushFailure = error
  }

  func stopFailingPushes() {
    persistentPushFailure = nil
  }

  /// pull 쪽을 `pages`번 정상으로 돌려준 뒤 다음 pull 한 번을 `error`로 실패시킨다(한 번 실패하면 해제된다).
  func failPullAfterPages(_ pages: Int, _ error: any Error = APIError.offline) {
    pullPagesBeforeFailure = (pages, error)
  }

  /// 다음 push 한 번에서 서버가 레코드를 적용한 뒤 응답을 돌려주기 전에 `hook`을 실행한다(응답이 오는 중에 기기에서 일어나는 일).
  func interceptNextPush(_ hook: @escaping @Sendable (ChangeSet) async -> Void) {
    nextPushHook = hook
  }

  // MARK: - 서버 상태 읽기

  /// 서버가 가진 레코드 전부(삭제 표시 포함). 순서는 `StoreRules.canonical`을 따른다.
  func records() -> ChangeSet {
    StoreRules.canonical(
      ChangeSet(
        categories: categories.records, todos: todos.records, routines: routines.records,
        routineSkips: routineSkips.records))
  }

  // MARK: - SyncAPI

  func push(_ changes: ChangeSet) async throws -> PushResult {
    pushLog.append(changes)
    if let failure = nextPushFailure {
      nextPushFailure = nil
      if failure.afterApplying { _ = try process(changes) }
      throw failure.error
    }
    if let error = persistentPushFailure { throw error }
    let result = try process(changes)
    if let hook = nextPushHook {
      nextPushHook = nil
      await hook(changes)
    }
    return result
  }

  func pull(since: Int64, limit: Int) async throws -> PullResult {
    pullLog.append(PullCall(since: since, limit: limit))
    // 계약 5장: `since < 0`과 `limit < 1`은 400이다(고쳐서 받아 주지 않는다). 실패 주입을 소모하지 않는다.
    guard since >= 0, limit >= 1 else { throw APIError.server(status: 400) }
    if let pending = pullPagesBeforeFailure {
      if pending.remaining == 0 {
        pullPagesBeforeFailure = nil
        throw pending.error
      }
      pullPagesBeforeFailure = (pending.remaining - 1, pending.error)
    }

    let limit = min(limit, Self.maxPullLimit)
    // 변경 번호는 종류와 관계없이 하나의 카운터라 번호만으로 순서가 정해진다.
    var candidates: [(seq: Int64, add: (inout ChangeSet) -> Void)] = []
    for row in categories.rows where row.seq > since { candidates.append((row.seq, { $0.categories.append(row.record) })) }
    for row in todos.rows where row.seq > since { candidates.append((row.seq, { $0.todos.append(row.record) })) }
    for row in routines.rows where row.seq > since { candidates.append((row.seq, { $0.routines.append(row.record) })) }
    for row in routineSkips.rows where row.seq > since {
      candidates.append((row.seq, { $0.routineSkips.append(row.record) }))
    }
    candidates.sort { $0.seq < $1.seq }

    let page = candidates.prefix(limit)
    var changes = ChangeSet()
    for candidate in page { candidate.add(&changes) }
    return PullResult(
      changes: changes, nextSeq: page.last?.seq ?? since, hasMore: candidates.count > limit)
  }

  // MARK: - push 처리

  /// push 전체를 한 번에 처리한다(서버는 한 트랜잭션이다). 합계가 500을 넘으면 아무것도 저장하지 않고 400으로 거절한다.
  private func process(_ changes: ChangeSet) throws -> PushResult {
    guard changes.count <= Self.maxPushRecords else { throw APIError.server(status: 400) }

    var items: [PushResult.Item] = []
    var rejected = ChangeSet()
    // `results`는 보낸 순서대로: categories, todos, routines, routineSkips 배열 순서.
    for record in changes.categories {
      let outcome = categories.receive(record, serverSeq: &serverSeq)
      items.append(.init(type: .category, id: record.id, status: outcome.status))
      if let kept = outcome.kept { rejected.categories.append(kept) }
    }
    for record in changes.todos {
      let outcome = todos.receive(record, serverSeq: &serverSeq)
      items.append(.init(type: .todo, id: record.id, status: outcome.status))
      if let kept = outcome.kept { rejected.todos.append(kept) }
    }
    for record in changes.routines {
      let outcome = routines.receive(record, serverSeq: &serverSeq)
      items.append(.init(type: .routine, id: record.id, status: outcome.status))
      if let kept = outcome.kept { rejected.routines.append(kept) }
    }
    for record in changes.routineSkips {
      let outcome = routineSkips.receive(record, serverSeq: &serverSeq)
      items.append(.init(type: .routineSkip, id: record.id, status: outcome.status))
      if let kept = outcome.kept { rejected.routineSkips.append(kept) }
    }
    return PushResult(results: items, rejected: rejected, serverSeq: serverSeq)
  }
}

/// 한 종류의 레코드와 마지막으로 적용된 변경 번호.
private struct ServerTable<R: SyncRecord> {
  struct Row {
    var record: R
    var seq: Int64
  }

  private var byID: [UUID: Row] = [:]

  var rows: [Row] { Array(byID.values) }
  var records: [R] { byID.values.map(\.record) }

  /// `kept`는 IGNORED일 때 서버가 유지한 레코드(응답의 `rejected`에 들어간다).
  struct Outcome {
    let status: PushStatus
    let kept: R?
  }

  /// 계약 4장 병합 표. `existing` = 이미 가진 레코드, `incoming` = 새로 받은 레코드.
  /// APPLIED일 때만 `serverSeq`를 하나 올려 그 번호를 레코드에 붙인다.
  mutating func receive(_ incoming: R, serverSeq: inout Int64) -> Outcome {
    let applied: Bool
    if let existing = byID[incoming.id]?.record {
      if existing.deletedAt != nil {
        applied = false  // 2. 기존에 deletedAt이 있다: 기존 유지
      } else if incoming.deletedAt != nil {
        applied = true  // 3. 수신에 deletedAt이 있다: updatedAt을 비교하지 않고 수신을 저장
      } else {
        // 4. 수신 updatedAt > 기존 updatedAt: 수신을 저장. 5. 같거나 이전: 기존 유지
        applied = Self.millis(incoming.updatedAt) > Self.millis(existing.updatedAt)
      }
    } else {
      applied = true  // 1. 기존이 없다: 수신을 저장
    }

    guard applied else { return Outcome(status: .ignored, kept: byID[incoming.id]?.record) }
    serverSeq += 1
    byID[incoming.id] = Row(record: incoming, seq: serverSeq)
    return Outcome(status: .applied, kept: nil)
  }

  /// 서버는 받은 시각 문자열의 밀리초를 그대로 비교한다(계약 1장). 밀리초 미만은 반올림하지 않고 버린다.
  /// `Date`는 Double이라 `.349`가 `.348999…`로 저장될 수 있어, 밀리초 경계에 1µs 여유를 두고 내린다.
  private static func millis(_ date: Date) -> Int64 {
    Int64((date.timeIntervalSince1970 * 1000 + 0.001).rounded(.down))
  }
}
