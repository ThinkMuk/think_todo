import Foundation

/// 동기화 한 번 = push(미전송이 있으면) → pull(`hasMore`가 `false`가 될 때까지). 계약 6장.
///
/// 화면은 서버를 기다리지 않는다. 엔진은 로컬 저장소를 읽고 쓰기만 하고, 호출이 실패하면 아무것도 잃지 않은 채
/// 결과(`Outcome`)만 돌려준다.
public actor SyncEngine {
  public enum Outcome: Sendable {
    case synced
    /// 네트워크 실패, 400 밖의 서버 오류, 저장소 오류. 다음 기회에 다시 한다.
    case offline
    case unauthorized
    /// push가 400으로 거절당했다(계약 6장 8번). 서버가 형식 오류로 보는 레코드가 미전송에 있다는 뜻이라 다시 해도
    /// 같은 결과다. 미전송 표시는 그대로이고 pull은 이어서 했다. `offline`과 달리 재시도로 풀리지 않으므로 드러내야 한다.
    case pushRejected
  }

  /// 계약 5장: push 한 번의 레코드 합계 상한.
  private static let maxBatchSize = 500

  private let store: any LocalStore
  private let api: any SyncAPI
  /// push 한 번에 보낼 레코드 수이자 pull 한 번에 받을 `limit`. 1...500으로 맞춘다.
  private let batchSize: Int
  private var inFlight: Task<Outcome, Never>?

  public init(store: any LocalStore, api: any SyncAPI, batchSize: Int = 500) {
    self.store = store
    self.api = api
    self.batchSize = min(max(batchSize, 1), Self.maxBatchSize)
  }

  /// 동기화를 한 번 실행한다. 이미 실행 중이면 새로 시작하지 않고 그 실행의 결과를 기다려 돌려준다.
  /// 실행이 끝난 뒤에 불리면 새로 실행한다.
  @discardableResult
  public func syncNow() async -> Outcome {
    if let inFlight { return await inFlight.value }
    let task = Task { await self.runAndFinish() }
    inFlight = task
    return await task.value
  }

  // MARK: - 내부

  /// 실행이 끝나는 곳에서 `inFlight`를 비운다. 이 사이에 `await`가 없어, 끝난 실행에 뒤늦게 합류하는 호출이 없다.
  private func runAndFinish() async -> Outcome {
    let outcome = await run()
    inFlight = nil
    return outcome
  }

  private func run() async -> Outcome {
    // push가 400이면 거절한 배치부터 미전송으로 남기고(첫 400에서 push를 멈춘다) pull은 계속한다. 이 기기가 밀린
    // 다른 기기의 변경을 계속 받아야 하기 때문이다. 결과로는 `pushRejected`를 돌려준다.
    var pushWasRejected = false
    do {
      do {
        try await push()
      } catch APIError.server(status: 400) {
        pushWasRejected = true
      }
      try await pull()
      return pushWasRejected ? .pushRejected : .synced
    } catch APIError.unauthorized {
      return .unauthorized
    } catch {
      // 네트워크 실패, 서버 오류, 저장소 오류는 조용히 넘기고 다음 기회에 다시 한다(미전송은 그대로 남아 있다).
      // 다만 pull이 실패해도 앞서 본 push 400은 가리지 않는다.
      return pushWasRejected ? .pushRejected : .offline
    }
  }

  /// 시작 시점의 미전송을 한 번 읽어 `batchSize`씩 보낸다. 다시 읽지 않으므로 push 도중에 고친 레코드는
  /// 이번 동기화에서 올라가지 않고 미전송으로 남아 다음 동기화에서 올라간다.
  private func push() async throws {
    var remaining = try await store.pending(limit: .max)
    while !remaining.isEmpty {
      let batch = StoreRules.oldestPending(remaining, limit: batchSize)
      let result = try await api.push(batch)
      // 보낸 시점 이후 다시 바뀌지 않은 레코드만 미전송 표시가 지워진다(저장소가 updatedAt으로 가른다).
      try await store.markPushed(batch)
      // 서버가 유지한 쪽(IGNORED)은 4장 규칙으로 로컬에 병합한다.
      if !result.rejected.isEmpty { try await store.mergeRemote(result.rejected) }
      remaining = remaining.removing(batch)
    }
  }

  /// 쪽마다 병합이 끝난 뒤에 `lastPulledSeq`를 저장한다. 병합이 멱등(4장 5번)이라, 둘 사이에서 실패해도
  /// 마지막으로 확정된 번호에서 다시 받으면 같은 결과가 된다.
  private func pull() async throws {
    var since = try await store.lastPulledSeq()
    while true {
      let page = try await api.pull(since: since, limit: batchSize)
      if !page.changes.isEmpty { try await store.mergeRemote(page.changes) }
      // 번호가 안 늘면 받을 것이 없다. `hasMore`가 참이어도(서버 이상) 같은 요청을 되풀이하지 않는다.
      guard page.nextSeq > since else { break }
      try await store.setLastPulledSeq(page.nextSeq)
      since = page.nextSeq
      if !page.hasMore { break }
    }
  }
}

extension ChangeSet {
  /// `sent`에 든 레코드(종류와 id가 같은 것)를 뺀 나머지.
  fileprivate func removing(_ sent: ChangeSet) -> ChangeSet {
    let categoryIDs = Set(sent.categories.map(\.id))
    let todoIDs = Set(sent.todos.map(\.id))
    let routineIDs = Set(sent.routines.map(\.id))
    let skipIDs = Set(sent.routineSkips.map(\.id))
    return ChangeSet(
      categories: categories.filter { !categoryIDs.contains($0.id) },
      todos: todos.filter { !todoIDs.contains($0.id) },
      routines: routines.filter { !routineIDs.contains($0.id) },
      routineSkips: routineSkips.filter { !skipIDs.contains($0.id) })
  }
}
