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
    /// 서버가 키를 거절했다(401). 같은 키로 다시 해도 같은 결과다. 로컬 데이터와 미전송 표시는 그대로 남는다.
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
  /// `resetPullPosition()`마다 올라간다. 실행이 시작할 때의 값을 들고 있다가 달라졌으면 그 뒤의 응답을 쓰지 않는다.
  private var pullGeneration = 0

  /// 받은 위치를 되돌리는 사이에 도는 실행이 끝난 경우. 되돌리기 전 연결의 응답이라 병합도 저장도 하지 않는다.
  private struct PullPositionWasReset: Error {}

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
    // 세대는 실행이 시작할 때 잡는다. push 중에 되돌려진 실행이 되돌린 뒤의 세대로 pull을 시작하지 않게 한다.
    let generation = pullGeneration
    let task = Task { await self.runAndFinish(generation) }
    inFlight = task
    return await task.value
  }

  /// 받은 위치(`lastPulledSeq`)를 0으로 되돌려 다음 pull이 처음부터(`since` 0) 받게 한다.
  /// 키나 서버 주소 변경처럼 서버가 기억하는 번호와 기기가 기억하는 번호가 더는 맞지 않을 때 쓴다.
  ///
  /// 로컬 레코드와 미전송 표시는 건드리지 않는다. 전체를 다시 받아도 병합이 멱등이고, 같거나 오래된 수신은 로컬을
  /// 바꾸지 않으므로(4장 4·5번) 미전송 수정과 삭제가 지워지지 않는다.
  ///
  /// 도는 동기화를 기다리지 않는다(응답이 없는 서버 때문에 키나 주소 변경이 막히지 않게). 대신 도는 실행은 push와 pull의
  /// 응답을 받은 뒤 되돌려졌는지 보고, 그랬다면 병합도 미전송 표시 지우기도 번호 저장도 하지 않고 `.offline`으로 끝난다.
  /// push 응답을 버려도 그 배치는 미전송으로 남아 다음 동기화에서 올라간다(멱등). 다만 미전송 표시를 지우는 호출이
  /// 이미 시작된 뒤에 불리면 그 배치의 표시는 지워진다. 되돌리기 직전에 push가 끝난 경우와 같은 결과다. 호출하는 쪽은 새 키나
  /// 주소를 저장한 뒤 옛 엔진에 이 호출을 하고 엔진을 새로 만들어, 이 호출 뒤에 시작하는 동기화가 옛 번호를 쓰지 않게 한다.
  public func resetPullPosition() async throws {
    pullGeneration += 1
    try await store.setLastPulledSeq(0)
  }

  // MARK: - 내부

  /// 실행이 끝나는 곳에서 `inFlight`를 비운다. 이 사이에 `await`가 없어, 끝난 실행에 뒤늦게 합류하는 호출이 없다.
  private func runAndFinish(_ generation: Int) async -> Outcome {
    let outcome = await run(generation)
    inFlight = nil
    return outcome
  }

  private func run(_ generation: Int) async -> Outcome {
    // push가 400이면 거절한 배치부터 미전송으로 남기고(첫 400에서 push를 멈춘다) pull은 계속한다. 이 기기가 밀린
    // 다른 기기의 변경을 계속 받아야 하기 때문이다. 결과로는 `pushRejected`를 돌려준다.
    var pushWasRejected = false
    do {
      do {
        try await push(generation)
      } catch APIError.server(status: 400) {
        pushWasRejected = true
      }
      try await pull(generation)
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
  /// 되돌려졌다면(`generation`이 달라졌다면) 옛 연결의 응답이므로 미전송 표시도 지우지 않고 유지된 쪽도 병합하지 않으며,
  /// 남은 배치도 보내지 않는다.
  private func push(_ generation: Int) async throws {
    var remaining = try await store.pending(limit: .max)
    while !remaining.isEmpty {
      guard generation == pullGeneration else { throw PullPositionWasReset() }
      let batch = StoreRules.oldestPending(remaining, limit: batchSize)
      let result = try await api.push(batch)
      guard generation == pullGeneration else { throw PullPositionWasReset() }
      // 보낸 시점 이후 다시 바뀌지 않은 레코드만 미전송 표시가 지워진다(저장소가 updatedAt으로 가른다).
      try await store.markPushed(batch)
      // 서버가 유지한 쪽(IGNORED)은 4장 규칙으로 로컬에 병합한다.
      // 미전송 표시를 지우는 사이에 되돌려졌다면 옛 서버의 것을 병합하지 않는다.
      guard generation == pullGeneration else { throw PullPositionWasReset() }
      if !result.rejected.isEmpty { try await store.mergeRemote(result.rejected) }
      remaining = remaining.removing(batch)
    }
  }

  /// 쪽마다 병합이 끝난 뒤에 `lastPulledSeq`를 저장한다. 병합이 멱등(4장 5번)이라, 둘 사이에서 실패해도
  /// 마지막으로 확정된 번호에서 다시 받으면 같은 결과가 된다.
  /// `generation`은 실행이 시작할 때 잡은 값이다. 도는 사이 `resetPullPosition()`이 불리면 그 뒤의 응답은 쓰지 않는다
  /// (되돌린 0을 옛 번호로 덮지 않게). push 도중에 불렸다면 옛 서버로 첫 요청도 보내지 않는다.
  /// 번호를 쓰는 중에 불렸다면 쓴 뒤에 알아채고 0으로 다시 쓴다.
  private func pull(_ generation: Int) async throws {
    var since = try await store.lastPulledSeq()
    while true {
      guard generation == pullGeneration else { throw PullPositionWasReset() }
      let page = try await api.pull(since: since, limit: batchSize)
      guard generation == pullGeneration else { throw PullPositionWasReset() }
      if !page.changes.isEmpty { try await store.mergeRemote(page.changes) }
      // 번호가 안 늘면 받을 것이 없다. `hasMore`가 참이어도(서버 이상) 같은 요청을 되풀이하지 않는다.
      guard page.nextSeq > since else { break }
      // 병합하는 사이에 되돌려졌을 수 있다. 저장 직전에 한 번 더 본다.
      guard generation == pullGeneration else { throw PullPositionWasReset() }
      try await store.setLastPulledSeq(page.nextSeq)
      // 번호를 쓰는 사이에 되돌려졌다면 옛 번호가 되돌린 0 뒤에 쓰였을 수 있다. 0으로 다시 써서 위와 같이 끝낸다.
      guard generation == pullGeneration else {
        try await store.setLastPulledSeq(0)
        throw PullPositionWasReset()
      }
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
