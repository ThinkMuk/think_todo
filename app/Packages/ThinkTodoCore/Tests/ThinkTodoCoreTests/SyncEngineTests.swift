import Foundation
import Testing
import os

@testable import ThinkTodoCore

// 밀리초 단위로 어긋나지 않는 시각. `ContractCoding.truncatedToMillis`가 내는 값과 같은 식으로 만든다.
private func at(_ millis: Int) -> Date {
  Date(timeIntervalSince1970: Double(1_800_000_000_000 + millis) / 1000)
}

private let day = CalendarDate(year: 2026, month: 12, day: 1)  // 화요일
private let nextDay = CalendarDate(year: 2026, month: 12, day: 2)

private func uuid(_ n: Int) -> UUID {
  UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", n))!
}

/// 테스트가 직접 움직이는 시계. 기기 둘이 같은 시계를 쓰고, 각 기기의 편집 시각은 테스트가 정한다.
private final class SyncTestClock: Sendable {
  private let state: OSAllocatedUnfairLock<Date>
  init(_ date: Date) { state = OSAllocatedUnfairLock(initialState: date) }
  var now: Date { state.withLock { $0 } }
  func set(_ date: Date) { state.withLock { $0 = date } }
}

/// 기기 하나: 저장소 + 서비스 + 엔진. 서버(`FakeServer`)는 기기들이 함께 쓴다.
private struct Device: Sendable {
  let store: InMemoryStore
  let service: TodoService
  let engine: SyncEngine

  init(server: FakeServer, clock: SyncTestClock, batchSize: Int = 500) {
    let store = InMemoryStore()
    self.store = store
    self.service = TodoService(store: store, now: { clock.now })
    self.engine = SyncEngine(store: store, api: server, batchSize: batchSize)
  }

  @discardableResult
  func sync() async -> SyncEngine.Outcome { await engine.syncNow() }

  func all() async -> ChangeSet { await store.fetchAll() }
  func todo(_ id: UUID) async -> Todo? { await all().todos.first { $0.id == id } }
  /// 미전송 레코드 전부(삭제 표시 포함).
  func pending() async -> ChangeSet { await store.pending(limit: .max) }
  func liveTodos() async -> [Todo] { await all().todos.filter { $0.deletedAt == nil } }
}

private func serverTodo(_ server: FakeServer, _ id: UUID) async -> Todo? {
  await server.records().todos.first { $0.id == id }
}

private func retitle(_ device: Device, _ id: UUID, to title: String) async throws {
  var todo = try #require(await device.todo(id))
  todo.title = title
  try await device.service.update(todo)
}

private func newRoutine(_ n: Int = 1) -> Routine {
  Routine(
    id: uuid(200 + n), title: "운동", memo: "30분", categoryId: nil, weekdays: Array(1...7),
    startDate: day, sortOrder: n, isActive: true, createdAt: at(0), updatedAt: at(0))
}

/// 한 번에 하나만 열리는 문. 게이트를 쓰는 테스트에서 push 호출을 붙잡아 두는 데 쓴다.
private actor Gate {
  private var isOpen = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func wait() async {
    if isOpen { return }
    await withCheckedContinuation { waiters.append($0) }
  }

  func open() {
    isOpen = true
    let pending = waiters
    waiters = []
    for waiter in pending { waiter.resume() }
  }
}

/// pull 응답을 서버가 만든 뒤 돌려주기 전에 붙잡아 두는 래퍼(응답이 오는 사이 기기에서 일어나는 일을 흉내 낸다).
/// `release`가 열린 뒤의 호출은 붙잡지 않는다.
private struct HoldingPullAPI: SyncAPI {
  let server: FakeServer
  let entered: Gate
  let release: Gate

  func push(_ changes: ChangeSet) async throws -> PushResult { try await server.push(changes) }

  func pull(since: Int64, limit: Int) async throws -> PullResult {
    let result = try await server.pull(since: since, limit: limit)
    await entered.open()
    await release.wait()
    return result
  }
}

/// push가 400으로 거절되는 응답을 돌려주기 전에 붙잡아 두는 래퍼. pull은 서버에 그대로 넘긴다.
private struct HoldingRejectedPushAPI: SyncAPI {
  let server: FakeServer
  let entered: Gate
  let release: Gate

  func push(_ changes: ChangeSet) async throws -> PushResult {
    await entered.open()
    await release.wait()
    throw APIError.server(status: 400)
  }

  func pull(since: Int64, limit: Int) async throws -> PullResult {
    try await server.pull(since: since, limit: limit)
  }
}

/// 저장소 호출 한 번의 앞에서 다른 일(초기화)을 끼워 넣을 수 있는 저장소(테스트 전용). 나머지는 `InMemoryStore`에 맡긴다.
/// 끼워 넣은 일이 끝난 뒤에 원래 호출이 일을 하므로, "호출이 저장소에 닿기 전에 다른 호출이 먼저 끝나는" 순서를 만든다.
private final class InterruptibleStore: LocalStore {
  enum Point: Sendable { case markPushed, mergeRemote, setLastPulledSeq }

  private let base = InMemoryStore()
  private let interruption = OSAllocatedUnfairLock<(point: Point, run: @Sendable () async -> Void)?>(
    initialState: nil)

  /// 다음 `point` 호출 한 번의 앞에서 `run`을 돌린다(한 번만).
  func interrupt(before point: Point, _ run: @escaping @Sendable () async -> Void) {
    interruption.withLock { $0 = (point, run) }
  }

  private func interrupt(at point: Point) async {
    let run: (@Sendable () async -> Void)? = interruption.withLock { state in
      guard let current = state, current.point == point else { return nil }
      state = nil
      return current.run
    }
    await run?()
  }

  func fetchAll() async throws -> ChangeSet { await base.fetchAll() }
  func fetchReference() async throws -> ChangeSet { await base.fetchReference() }
  func fetchTodos(dates: [CalendarDate], ids: [UUID]) async throws -> [Todo] {
    await base.fetchTodos(dates: dates, ids: ids)
  }
  func saveLocal(_ changes: ChangeSet) async throws { await base.saveLocal(changes) }
  func pending(limit: Int) async throws -> ChangeSet { await base.pending(limit: limit) }
  func markPushed(_ sent: ChangeSet) async throws {
    await interrupt(at: .markPushed)
    await base.markPushed(sent)
  }
  func mergeRemote(_ changes: ChangeSet) async throws {
    await interrupt(at: .mergeRemote)
    await base.mergeRemote(changes)
  }
  func lastPulledSeq() async throws -> Int64 { await base.lastPulledSeq() }
  func setLastPulledSeq(_ seq: Int64) async throws {
    await interrupt(at: .setLastPulledSeq)
    await base.setLastPulledSeq(seq)
  }
}

@Suite struct SyncEngineTests {
  // MARK: - 기기 둘이 서버 하나로 수렴한다

  @Test func offlineCreatedItemUploadsLater() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)

    // 동기화하지 않은 채(오프라인) 만든 할 일은 A에만 있고 미전송이다.
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)
    #expect(await server.records().todos.isEmpty)
    #expect(await a.pending().todos.map(\.id) == [todo.id])

    #expect(await a.sync() == .synced)
    #expect(await serverTodo(server, todo.id)?.title == "책 읽기")
    #expect(await a.pending().isEmpty)

    #expect(await b.sync() == .synced)
    #expect(await b.todo(todo.id)?.title == "책 읽기")
    #expect(await b.pending().isEmpty)
  }

  @Test(arguments: [true, false])
  func laterEditWinsAcrossDevices(aSyncsFirst: Bool) async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "원본", date: day, categoryId: nil)
    await a.sync()
    await b.sync()

    // 둘 다 오프라인에서 고친다. B가 더 늦게 고쳤다.
    clock.set(at(2000))
    try await retitle(a, todo.id, to: "A의 수정")
    clock.set(at(3000))
    try await retitle(b, todo.id, to: "B의 수정")

    // 어느 쪽이 먼저 올려도 결과는 같다. 먼저 올린 쪽이 늦게 고친 값을 만나면 rejected로 받아 병합한다.
    if aSyncsFirst {
      await a.sync()
      await b.sync()
    } else {
      await b.sync()
      await a.sync()
    }
    await a.sync()
    await b.sync()

    #expect(await a.todo(todo.id)?.title == "B의 수정")
    #expect(await b.todo(todo.id)?.title == "B의 수정")
    #expect(await serverTodo(server, todo.id)?.title == "B의 수정")
    #expect(await a.pending().isEmpty)
    #expect(await b.pending().isEmpty)
  }

  @Test func deletedItemDoesNotReviveOnOtherDevice() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "원본", date: day, categoryId: nil)
    await a.sync()
    await b.sync()

    clock.set(at(2000))
    try await a.service.delete(todo: todo.id)
    await a.sync()

    // B는 삭제를 모른 채 더 늦게 고친다. 늦은 수정이어도 삭제가 이긴다.
    clock.set(at(3000))
    try await retitle(b, todo.id, to: "B의 수정")

    // 서버는 B의 수정을 거절하고(IGNORED) 삭제된 레코드를 rejected로 돌려준다. 그 뒤 pull이 실패해도
    // B는 rejected를 4장 규칙으로 병합해 이미 삭제 상태이고, 미전송 표시도 없다.
    await server.failPullAfterPages(0)
    #expect(await b.sync() == .offline)
    #expect(await b.todo(todo.id)?.deletedAt != nil)
    #expect(await b.pending().isEmpty)
    #expect(await b.sync() == .synced)

    let onA = try #require(await a.todo(todo.id))
    let onB = try #require(await b.todo(todo.id))
    let onServer = try #require(await serverTodo(server, todo.id))
    #expect(onA.deletedAt != nil)
    #expect(onB.deletedAt != nil)
    #expect(onServer.deletedAt != nil)
    #expect(onB == onA)
    #expect(onServer == onA)
    #expect(await b.pending().isEmpty)

    await a.sync()
    #expect(await a.liveTodos().isEmpty)
    #expect(await b.liveTodos().isEmpty)
  }

  @Test func bothDevicesAcceptSameRoutineYieldsOneTodo() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let routine = newRoutine()
    try await a.service.save(routine: routine)
    await a.sync()
    await b.sync()

    // 둘 다 오프라인에서 같은 날의 후보를 받아들인다. id가 (루틴, 날짜)로 정해지므로 같은 레코드다.
    clock.set(at(2000))
    try await a.service.accept(routine: routine, on: day)
    clock.set(at(2500))
    try await b.service.accept(routine: routine, on: day)

    await a.sync()
    await b.sync()
    await a.sync()

    let todoID = DeterministicID.routineTodo(routineId: routine.id, date: day)
    let onA = await a.liveTodos()
    let onB = await b.liveTodos()
    let onServer = await server.records().todos
    #expect(onA.map(\.id) == [todoID])
    #expect(onB.map(\.id) == [todoID])
    #expect(onServer.map(\.id) == [todoID])
    #expect(onA == onB)
    #expect(await a.pending().isEmpty)
    #expect(await b.pending().isEmpty)
    #expect(try await a.service.day(day).candidates.isEmpty)
    #expect(try await b.service.day(day).candidates.isEmpty)
  }

  @Test func deletedRoutineTodoNotRevivedByLateAccept() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let routine = newRoutine()
    try await a.service.save(routine: routine)
    await a.sync()
    await b.sync()  // 이 뒤로 B는 오프라인이다

    // A: 수락 -> 삭제, 둘 다 동기화
    clock.set(at(2000))
    let accepted = try await a.service.accept(routine: routine, on: day)
    await a.sync()
    clock.set(at(3000))
    try await a.service.delete(todo: accepted.id)
    await a.sync()

    // B: 삭제를 모른 채 더 늦게 같은 후보를 수락하고 동기화한다.
    clock.set(at(4000))
    let late = try await b.service.accept(routine: routine, on: day)
    #expect(late.id == accepted.id)
    #expect(await b.sync() == .synced)
    await a.sync()

    // 양쪽과 서버 모두 삭제 상태이고, 그 날의 후보로도 돌아오지 않는다.
    #expect(await a.todo(accepted.id)?.deletedAt != nil)
    #expect(await b.todo(accepted.id)?.deletedAt != nil)
    #expect(await serverTodo(server, accepted.id)?.deletedAt != nil)
    #expect(await b.pending().isEmpty)
    let dayOnA = try await a.service.day(day)
    let dayOnB = try await b.service.day(day)
    #expect(dayOnA.groups.isEmpty)
    #expect(dayOnB.groups.isEmpty)
    #expect(dayOnA.candidates.isEmpty)
    #expect(dayOnB.candidates.isEmpty)
  }

  @Test func skipOnOneAcceptOnOtherLeavesTodo() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let routine = newRoutine()
    try await a.service.save(routine: routine)
    await a.sync()
    await b.sync()

    // 같은 날의 후보를 A는 건너뛰고 B는 수락한다(둘 다 오프라인).
    clock.set(at(2000))
    try await a.service.skip(routine: routine, on: day)
    clock.set(at(2100))
    let accepted = try await b.service.accept(routine: routine, on: day)

    await a.sync()
    await b.sync()
    await a.sync()

    // 건너뛰기는 할 일을 지우지 않는다. 할 일은 남고, 후보로는 안 나온다.
    let skipID = DeterministicID.routineSkip(routineId: routine.id, date: day)
    for device in [a, b] {
      #expect(await device.liveTodos().map(\.id) == [accepted.id])
      #expect(await device.all().routineSkips.map(\.id) == [skipID])
      let snapshot = try await device.service.day(day)
      #expect(snapshot.groups.flatMap(\.todos).map(\.id) == [accepted.id])
      #expect(snapshot.candidates.isEmpty)
    }
    #expect(await serverTodo(server, accepted.id)?.deletedAt == nil)
    #expect(await server.records().routineSkips.map(\.id) == [skipID])
  }

  // MARK: - 실패와 재시도

  @Test func pushFailureKeepsPendingAndRetries() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)

    await server.failNextPush()
    #expect(await a.sync() == .offline)
    #expect(await a.pending().todos.map(\.id) == [todo.id])
    #expect(await server.records().todos.isEmpty)
    // push가 실패하면 pull로 넘어가지 않는다.
    #expect(await server.pullLog.isEmpty)

    #expect(await a.sync() == .synced)
    #expect(await a.pending().isEmpty)
    #expect(await serverTodo(server, todo.id)?.title == "책 읽기")
  }

  @Test func unauthorizedKeepsLocalDataAndPending() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)
    let before = await a.all()

    await server.failNextPush(APIError.unauthorized)
    #expect(await a.sync() == .unauthorized)

    // 로컬 데이터는 그대로이고 미전송도 남는다. 키가 다시 받아들여진 뒤의 동기화에서 올라간다.
    #expect(await a.all() == before)
    #expect(await a.pending().todos.map(\.id) == [todo.id])
    #expect(await a.sync() == .synced)
    #expect(await serverTodo(server, todo.id) != nil)
  }

  @Test func repeatedSyncIsIdempotent() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let routine = newRoutine()
    try await a.service.save(category: ThinkTodoCore.Category(
      id: uuid(1), name: "공부", color: "#F2C94C", sortOrder: 0, createdAt: at(0), updatedAt: at(0)))
    try await a.service.save(routine: routine)
    try await a.service.accept(routine: routine, on: day)
    try await a.service.skip(routine: routine, on: nextDay)
    _ = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)

    // 연속 세 번. 첫 번째만 올리고, 서버의 변경 번호는 레코드 수(5)에서 움직이지 않는다.
    for _ in 0..<3 { #expect(await a.sync() == .synced) }
    #expect(await server.serverSeq == 5)
    #expect(await server.pushLog.count == 1)
    #expect(await a.pending().isEmpty)

    // 받기만 하는 기기도 마찬가지다. 받은 레코드가 미전송이 되어 다시 올라가면 안 된다.
    for _ in 0..<3 { #expect(await b.sync() == .synced) }
    #expect(await server.serverSeq == 5)
    #expect(await server.pushLog.count == 1)
    #expect(await b.pending().isEmpty)
    #expect(await b.all() == a.all())
  }

  // MARK: - push 400 거절 (계약 6장 8번)

  @Test func pushRejectedKeepsPendingAndStillPulls() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let remote = try await b.service.addTodo(title: "다른 기기", date: day, categoryId: nil)
    #expect(await b.sync() == .synced)
    clock.set(at(2000))
    let local = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)
    let pullsBefore = await server.pullLog.count

    await server.failNextPush(APIError.server(status: 400))
    // `.offline`이 아니라 따로 구분되는 결과다.
    #expect(await a.sync() == .pushRejected)

    // 미전송 표시는 그대로이고, 서버는 아무것도 받지 못했다.
    #expect(await a.pending().todos.map(\.id) == [local.id])
    #expect(await serverTodo(server, local.id) == nil)
    // push가 400이어도 pull은 이어서 했고, 다른 기기의 변경이 병합됐다.
    #expect(await server.pullLog.count == pullsBefore + 1)
    #expect(await a.todo(remote.id)?.title == "다른 기기")
    #expect(await a.store.lastPulledSeq() == server.serverSeq)

    // 거절은 한 번뿐이었으므로 다음 동기화에서 올라간다.
    #expect(await a.sync() == .synced)
    #expect(await a.pending().isEmpty)
    #expect(await serverTodo(server, local.id)?.title == "책 읽기")
  }

  @Test func firstPushRejectionStopsTheRemainingBatches() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock, batchSize: 1)
    for n in 1...3 {
      clock.set(at(1000 * n))
      _ = try await a.service.addTodo(title: "할 일 \(n)", date: day, categoryId: nil)
    }

    await server.failNextPush(APIError.server(status: 400))
    #expect(await a.sync() == .pushRejected)
    // 첫 배치가 400이면 push는 거기서 멈춘다. 거절된 배치와 남은 배치가 모두 미전송이다.
    #expect(await server.pushLog.count == 1)
    #expect(await a.pending().count == 3)

    #expect(await a.sync() == .synced)
    #expect(await server.pushLog.count == 4)
    #expect(await a.pending().isEmpty)
    #expect(await server.records().todos.count == 3)
  }

  @Test func pushRejectionIsNotHiddenByPullFailure() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)

    await server.failNextPush(APIError.server(status: 400))
    await server.failPullAfterPages(0)
    #expect(await a.sync() == .pushRejected)
    #expect(await server.pullLog.count == 1)
    #expect(await a.pending().todos.map(\.id) == [todo.id])
  }

  @Test func unauthorizedPullOutranksPushRejection() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)

    await server.failNextPush(APIError.server(status: 400))
    await server.failPullAfterPages(0, APIError.unauthorized)
    #expect(await a.sync() == .unauthorized)
    #expect(await a.pending().todos.map(\.id) == [todo.id])
  }

  @Test(arguments: [404, 409, 413, 500, 503])
  func serverErrorsOtherThan400StayOfflineAndSkipPull(status: Int) async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)

    await server.failNextPush(APIError.server(status: status))
    #expect(await a.sync() == .offline)
    #expect(await server.pullLog.isEmpty)
    #expect(await a.pending().todos.map(\.id) == [todo.id])
  }

  @Test func persistentPushRejectionKeepsMergingRemoteChanges() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let local = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)

    for round in 1...3 {
      // 다른 기기의 변경은 서버에 올라가 있다(실패 주입은 서버 전체에 걸리므로 잠시 푼다).
      await server.stopFailingPushes()
      clock.set(at(1000 + 1000 * round))
      let remote = try await b.service.addTodo(title: "원격 \(round)", date: day, categoryId: nil)
      #expect(await b.sync() == .synced)

      await server.failEveryPush()
      #expect(await a.sync() == .pushRejected)
      #expect(await a.todo(remote.id)?.title == "원격 \(round)")
      #expect(await a.pending().todos.map(\.id) == [local.id])
    }
    #expect(await serverTodo(server, local.id) == nil)

    // 거절 원인이 사라지면 같은 미전송이 올라간다.
    await server.stopFailingPushes()
    #expect(await a.sync() == .synced)
    #expect(await a.pending().isEmpty)
    #expect(await serverTodo(server, local.id)?.title == "책 읽기")
  }

  // MARK: - 응답을 잃은 push

  @Test func lostPushResponseConvergesOnNextSyncWithoutDuplicating() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)

    // 서버는 적용했지만 응답이 오지 않았다. A는 적용된 줄 모르고 미전송으로 남겨 둔다.
    await server.failNextPush(APIError.offline, afterApplying: true)
    #expect(await a.sync() == .offline)
    #expect(await serverTodo(server, todo.id)?.title == "책 읽기")
    #expect(await server.serverSeq == 1)
    #expect(await a.pending().todos.map(\.id) == [todo.id])
    #expect(await server.pullLog.isEmpty)

    // 다음 동기화에서 같은 레코드를 다시 보낸다. 서버는 무시하고(번호가 늘지 않는다) A는 미전송을 비운다.
    #expect(await a.sync() == .synced)
    #expect(await server.pushLog.count == 2)
    #expect(await server.serverSeq == 1)
    #expect(await server.records().todos.count == 1)
    #expect(await a.pending().isEmpty)
    #expect(await a.todo(todo.id) == serverTodo(server, todo.id))

    // 더 해도 변하지 않고, 다른 기기도 같은 상태가 된다.
    #expect(await a.sync() == .synced)
    #expect(await server.pushLog.count == 2)
    #expect(await b.sync() == .synced)
    #expect(await b.all() == a.all())
    #expect(await server.serverSeq == 1)
  }

  // MARK: - push 도중의 변경

  @Test func editDuringPushStaysPending() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "v1", date: day, categoryId: nil)
    await a.sync()
    await b.sync()

    clock.set(at(2000))
    try await retitle(a, todo.id, to: "v2")
    // 서버가 v2를 받아 적용한 뒤 응답이 오는 사이에 같은 할 일을 다시 고친다.
    await server.interceptNextPush { _ in
      do { try await retitle(a, todo.id, to: "v3") } catch { Issue.record(error) }
    }

    #expect(await a.sync() == .synced)
    // 첫 동기화 직후: v3는 아직 미전송이고, 서버는 v2다. 돌려받은 v2가 v3를 덮지도 않는다.
    #expect(await a.todo(todo.id)?.title == "v3")
    #expect(await a.pending().todos.map(\.id) == [todo.id])
    #expect(await serverTodo(server, todo.id)?.title == "v2")

    #expect(await a.sync() == .synced)
    #expect(await serverTodo(server, todo.id)?.title == "v3")
    #expect(await a.pending().isEmpty)

    await b.sync()
    #expect(await b.todo(todo.id)?.title == "v3")
  }

  @Test func deleteDuringPushStaysPending() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "v1", date: day, categoryId: nil)
    await a.sync()
    await b.sync()

    clock.set(at(2000))
    try await retitle(a, todo.id, to: "v2")
    // 서버가 v2를 받아 적용한 뒤 응답이 오는 사이에 그 할 일을 지운다.
    await server.interceptNextPush { _ in
      do { try await a.service.delete(todo: todo.id) } catch { Issue.record(error) }
    }

    #expect(await a.sync() == .synced)
    // 첫 동기화 직후: 삭제는 아직 미전송이고, 서버에는 살아 있는 v2가 있다. 돌려받은 v2가 삭제를 되살리지도 않는다.
    #expect(await a.todo(todo.id)?.deletedAt != nil)
    #expect(await a.pending().todos.map(\.id) == [todo.id])
    #expect(await serverTodo(server, todo.id)?.deletedAt == nil)

    #expect(await a.sync() == .synced)
    #expect(await serverTodo(server, todo.id)?.deletedAt != nil)
    #expect(await a.pending().isEmpty)

    await b.sync()
    #expect(await b.todo(todo.id)?.deletedAt != nil)
  }

  // MARK: - pull, 배치, 동시 호출

  @Test func pullResumesFromLastCommittedSeqAfterFailure() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    var ids: Set<UUID> = []
    for n in 1...5 {
      ids.insert(try await a.service.addTodo(title: "할 일 \(n)", date: day, categoryId: nil).id)
    }
    await a.sync()
    #expect(await server.serverSeq == 5)

    // B는 한 쪽에 2개씩 받는다. 둘째 쪽까지 받은 뒤 셋째 pull이 실패한다.
    let b = Device(server: server, clock: clock, batchSize: 2)
    let pullsBefore = await server.pullLog.count
    await server.failPullAfterPages(2)
    #expect(await b.sync() == .offline)
    #expect(await b.store.lastPulledSeq() == 4)
    #expect(await b.all().todos.count == 4)

    #expect(await b.sync() == .synced)
    #expect(Set(await b.all().todos.map(\.id)) == ids)
    #expect(await b.store.lastPulledSeq() == 5)
    // 다음 동기화는 0이 아니라 마지막으로 확정된 번호(4)에서 이어 받는다.
    let pulls = await server.pullLog.dropFirst(pullsBefore)
    #expect(pulls.map(\.since) == [0, 2, 4, 4])
    #expect(pulls.allSatisfy { $0.limit == 2 })
  }

  // MARK: - 받은 위치 되돌리기

  @Test func resetPullPositionMakesTheNextPullStartFromZero() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let first = try await a.service.addTodo(title: "하나", date: day, categoryId: nil)
    let second = try await a.service.addTodo(title: "둘", date: day, categoryId: nil)
    await a.sync()
    await b.sync()
    #expect(await b.store.lastPulledSeq() == 2)

    // B가 오프라인에서 하나를 고치고 둘을 지웠다: 둘 다 미전송이다.
    clock.set(at(2000))
    try await retitle(b, first.id, to: "B의 수정")
    try await b.service.delete(todo: second.id)
    let recordsBefore = await b.all()
    let pendingBefore = await b.pending()
    #expect(Set(pendingBefore.todos.map(\.id)) == [first.id, second.id])

    try await b.engine.resetPullPosition()

    // 번호만 0이 된다. 로컬 레코드와 미전송 표시는 그대로다.
    #expect(await b.store.lastPulledSeq() == 0)
    #expect(await b.all() == recordsBefore)
    #expect(await b.pending() == pendingBefore)

    let pullsBefore = await server.pullLog.count
    #expect(await b.sync() == .synced)
    let pulls = await server.pullLog.dropFirst(pullsBefore)
    #expect(pulls.map(\.since) == [0], "초기화 뒤 첫 pull은 처음부터 받는다")

    // 다시 받은 서버의 예전 레코드가 B의 변경을 덮지 않았고, B의 변경은 서버에 올라갔다.
    #expect(await b.todo(first.id)?.title == "B의 수정")
    #expect(await b.todo(second.id)?.deletedAt != nil)
    #expect(await b.all().todos.count == 2)
    #expect(await b.pending().isEmpty)
    #expect(await serverTodo(server, first.id)?.title == "B의 수정")
    #expect(await serverTodo(server, second.id)?.deletedAt != nil)
    #expect(await b.store.lastPulledSeq() == server.serverSeq)
  }

  @Test func fullRePullKeepsPendingChangesThatCouldNotBePushed() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let first = try await a.service.addTodo(title: "하나", date: day, categoryId: nil)
    let second = try await a.service.addTodo(title: "둘", date: day, categoryId: nil)
    await a.sync()
    await b.sync()

    clock.set(at(2000))
    try await retitle(b, first.id, to: "B의 수정")
    try await b.service.delete(todo: second.id)
    let recordsBefore = await b.all()
    let pendingBefore = await b.pending()

    // 서버가 push를 계속 거절해 미전송이 남은 채로 처음부터 다시 받는다.
    await server.failEveryPush()
    try await b.engine.resetPullPosition()
    let pullsBefore = await server.pullLog.count
    #expect(await b.sync() == .pushRejected)

    let pulls = await server.pullLog.dropFirst(pullsBefore)
    #expect(pulls.first?.since == 0)
    // 서버가 돌려준 예전 버전(같거나 더 오래됨)은 무시되고, 로컬의 수정과 삭제는 미전송으로 남는다.
    #expect(await b.all() == recordsBefore)
    #expect(await b.pending() == pendingBefore)
  }

  @Test(.timeLimit(.minutes(1)))
  func resetDuringAPullResponseKeepsThePositionAtZero() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)
    await a.sync()
    #expect(await server.serverSeq == 1)

    // 기기 B의 pull이 서버 응답을 받아 오는 중에 위치를 되돌린다(키 변경, 주소 변경).
    let store = InMemoryStore()
    let entered = Gate()
    let release = Gate()
    let engine = SyncEngine(store: store, api: HoldingPullAPI(server: server, entered: entered, release: release))
    let run = Task { await engine.syncNow() }
    await entered.wait()
    try await engine.resetPullPosition()
    await release.open()

    // 되돌리기 전 기준의 응답은 번호를 올리지도 병합되지도 않는다. 끝난 동기화는 다음 기회에 다시 한다.
    #expect(await run.value == .offline)
    #expect(await store.lastPulledSeq() == 0)
    #expect(await store.fetchAll().isEmpty)

    // 다음 동기화는 처음부터 받는다.
    #expect(await engine.syncNow() == .synced)
    #expect(await store.fetchAll().todos.map(\.id) == [todo.id])
    #expect(await store.lastPulledSeq() == 1)
  }

  @Test(.timeLimit(.minutes(1)))
  func resetWhileThePositionIsBeingSavedLeavesZero() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)
    await a.sync()

    let store = InterruptibleStore()
    let engine = SyncEngine(store: store, api: server)
    // 번호를 쓰는 호출이 저장소에 닿기 전에 초기화가 끝난다: 0이 먼저 쓰이고 옛 번호가 그 뒤에 쓰이는 순서다.
    store.interrupt(before: .setLastPulledSeq) { try? await engine.resetPullPosition() }

    #expect(await engine.syncNow() == .offline)
    #expect(try await store.lastPulledSeq() == 0, "옛 번호가 0을 덮은 채로 남으면 안 된다")

    // 다음 동기화는 처음부터 받는다.
    let pullsBefore = await server.pullLog.count
    #expect(await engine.syncNow() == .synced)
    #expect(await server.pullLog.dropFirst(pullsBefore).map(\.since) == [0])
    #expect(try await store.fetchAll().todos.map(\.id) == [todo.id])
    #expect(try await store.lastPulledSeq() == 1)
  }

  @Test(.timeLimit(.minutes(1)))
  func resetWhileMergingDoesNotSaveThePosition() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)
    await a.sync()

    let store = InterruptibleStore()
    let engine = SyncEngine(store: store, api: server)
    // 받은 쪽을 병합하는 사이에 초기화한다(저장 직전의 두 번째 확인이 잡는다).
    store.interrupt(before: .mergeRemote) { try? await engine.resetPullPosition() }

    #expect(await engine.syncNow() == .offline)
    #expect(try await store.lastPulledSeq() == 0)

    let pullsBefore = await server.pullLog.count
    #expect(await engine.syncNow() == .synced)
    #expect(await server.pullLog.dropFirst(pullsBefore).map(\.since) == [0])
    #expect(try await store.fetchAll().todos.map(\.id) == [todo.id])
    #expect(try await store.lastPulledSeq() == 1)
  }

  @Test(.timeLimit(.minutes(1)))
  func resetWhileAPushIsInFlightKeepsTheOldServerOutOfTheStoreAndThePosition() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let b = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "원래", date: day, categoryId: nil)
    await a.sync()
    await b.sync()
    // B가 더 나중에 고쳐 서버에 올렸고, A는 그보다 앞선 시각에 고쳤다: A의 push는 서버가 B의 것을 유지해 `rejected`로 돌아온다.
    clock.set(at(3000))
    try await retitle(b, todo.id, to: "B의 수정")
    await b.sync()
    clock.set(at(2000))
    try await retitle(a, todo.id, to: "A의 수정")
    let pendingBefore = await a.pending()
    let recordsBefore = await a.all()
    #expect(await a.store.lastPulledSeq() == 1)

    // 서버가 A의 push를 받아 응답을 돌려주기 전에 붙잡아 두고, 그사이 연결을 바꾼다(위치를 되돌린다).
    let entered = Gate()
    let release = Gate()
    await server.interceptNextPush { _ in
      await entered.open()
      await release.wait()
    }
    let pullsBefore = await server.pullLog.count
    let run = Task { await a.sync() }
    await entered.wait()
    try await a.engine.resetPullPosition()
    await release.open()

    // 옛 서버의 응답은 로컬 저장소에 아무것도 쓰지 않는다: 미전송 표시는 그대로이고(새 서버로 올라간다), 유지된 쪽도 병합하지 않고,
    // 옛 서버에서 처음부터 받지도 않으며, 받은 위치는 0으로 남는다.
    #expect(await run.value == .offline)
    #expect(await a.all() == recordsBefore)
    #expect(await a.pending() == pendingBefore)
    #expect(await server.pullLog.count == pullsBefore, "되돌린 뒤에는 옛 서버로 pull을 보내지 않는다")
    #expect(await a.store.lastPulledSeq() == 0)

    // 되돌린 뒤 시작하는 동기화는 처음부터 받는다.
    #expect(await a.sync() == .synced)
    #expect(await server.pullLog.dropFirst(pullsBefore).map(\.since) == [0])
    #expect(await a.store.lastPulledSeq() == 2)
  }

  @Test(.timeLimit(.minutes(1)))
  func resetWhileClearingPendingMarksDoesNotMergeTheKeptSideOrPull() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let b = Device(server: server, clock: clock)
    let store = InterruptibleStore()
    let service = TodoService(store: store, now: { clock.now })
    let engine = SyncEngine(store: store, api: server)
    let todo = try await service.addTodo(title: "원래", date: day, categoryId: nil)
    await engine.syncNow()
    await b.sync()
    // B가 더 나중에 고쳐 서버에 올렸고, A는 그보다 앞선 시각에 고쳤다: A의 push는 서버가 B의 것을 유지해 `rejected`로 돌아온다.
    clock.set(at(3000))
    try await retitle(b, todo.id, to: "B의 수정")
    await b.sync()
    clock.set(at(2000))
    var edited = try #require(try await store.fetchAll().todos.first { $0.id == todo.id })
    edited.title = "A의 수정"
    try await service.update(edited)
    let recordsBefore = try await store.fetchAll()
    #expect(try await store.lastPulledSeq() == 1)

    // 응답을 받은 뒤 미전송 표시를 지우는 호출이 저장소에 닿기 전에 위치를 되돌린다.
    store.interrupt(before: .markPushed) { try? await engine.resetPullPosition() }
    let pullsBefore = await server.pullLog.count
    #expect(await engine.syncNow() == .offline)

    // 서버가 유지한 쪽(B의 수정)은 옛 서버의 것이라 병합하지 않고, 옛 서버로 pull도 보내지 않으며, 받은 위치는 0으로 남는다.
    #expect(try await store.fetchAll() == recordsBefore, "유지된 쪽을 병합하면 B의 수정으로 바뀐다")
    #expect(await server.pullLog.count == pullsBefore, "되돌린 뒤에는 옛 서버로 pull을 보내지 않는다")
    #expect(try await store.lastPulledSeq() == 0)
  }

  @Test(.timeLimit(.minutes(1)))
  func resetWhileAPushIsInFlightStopsTheNextBatches() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock, batchSize: 1)
    _ = try await a.service.addTodo(title: "하나", date: day, categoryId: nil)
    _ = try await a.service.addTodo(title: "둘", date: day, categoryId: nil)

    let entered = Gate()
    let release = Gate()
    await server.interceptNextPush { _ in
      await entered.open()
      await release.wait()
    }
    let run = Task { await a.sync() }
    await entered.wait()
    try await a.engine.resetPullPosition()
    await release.open()

    #expect(await run.value == .offline)
    #expect(await server.pushLog.count == 1, "되돌린 뒤에는 남은 배치를 옛 서버로 보내지 않는다")
    #expect(await a.pending().todos.count == 2, "옛 서버가 받았어도 이 기기는 표시를 지우지 않는다")
  }

  @Test(.timeLimit(.minutes(1)))
  func resetWhileARejectedPushIsInFlightDoesNotPullFromTheOldServer() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let store = InMemoryStore()
    let service = TodoService(store: store, now: { clock.now })
    _ = try await service.addTodo(title: "하나", date: day, categoryId: nil)

    // 옛 서버가 push를 400으로 거절하는 응답을 붙잡아 두고, 그사이 연결을 바꾼다. 400 뒤에도 pull은 이어서 하지만,
    // 되돌린 뒤라면 그 pull은 옛 서버로 나가지 않는다.
    let entered = Gate()
    let release = Gate()
    let engine = SyncEngine(
      store: store, api: HoldingRejectedPushAPI(server: server, entered: entered, release: release))
    let run = Task { await engine.syncNow() }
    await entered.wait()
    try await engine.resetPullPosition()
    await release.open()

    // 거절은 옛 연결에 대한 결과다(스케줄러가 세대로 걸러낸다). 어느 쪽이든 옛 서버에서 받아 오지 않는다.
    #expect(await run.value == .pushRejected)
    #expect(await server.pullLog.isEmpty)
    #expect(await store.lastPulledSeq() == 0)
    #expect(await store.pending(limit: .max).todos.count == 1)
  }

  @Test func pushSplitsIntoBatches() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let todos = (0..<1200).map { n in
      Todo(
        id: uuid(1000 + n), date: day, title: "할 일 \(n)", memo: nil, categoryId: nil, isDone: false,
        doneAt: nil, sortOrder: n, routineId: nil, createdAt: at(n), updatedAt: at(n))
    }
    await a.store.saveLocal(ChangeSet(todos: todos))

    #expect(await a.sync() == .synced)
    let pushes = await server.pushLog
    #expect(pushes.map(\.count) == [500, 500, 200])
    // 오래된 것부터 보낸다.
    #expect(Set(pushes[0].todos.map(\.id)) == Set((0..<500).map { uuid(1000 + $0) }))
    #expect(Set(pushes[2].todos.map(\.id)) == Set((1000..<1200).map { uuid(1000 + $0) }))
    #expect(await server.serverSeq == 1200)
    #expect(await a.pending().isEmpty)
    #expect(await a.store.lastPulledSeq() == 1200)
  }

  @Test(.timeLimit(.minutes(1)))
  func concurrentSyncNowRunsOnce() async throws {
    let server = FakeServer()
    let clock = SyncTestClock(at(1000))
    let a = Device(server: server, clock: clock)
    let todo = try await a.service.addTodo(title: "책 읽기", date: day, categoryId: nil)

    // 첫 push를 붙잡아 두고, 그동안 syncNow를 더 부른다.
    let entered = Gate()
    let release = Gate()
    await server.interceptNextPush { _ in
      await entered.open()
      await release.wait()
    }
    let first = Task { await a.sync() }
    await entered.wait()
    let others = (0..<4).map { _ in Task { await a.sync() } }
    try await Task.sleep(for: .milliseconds(300))
    // 중복 방지가 없으면 나머지 호출이 같은 미전송을 다시 올려 이 시점에 push가 2회 이상이 된다.
    #expect(await server.pushLog.count == 1)
    await release.open()

    var outcomes = [await first.value]
    for task in others { outcomes.append(await task.value) }
    #expect(outcomes.allSatisfy { $0 == .synced })
    #expect(await server.pushLog.count == 1)
    #expect(await serverTodo(server, todo.id) != nil)
    #expect(await a.pending().isEmpty)
  }
}
