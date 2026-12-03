import Foundation
import Testing
import ThinkTodoCore
import os

@testable import ThinkTodo

/// 날짜별 읽기를 붙들었다 놓는 문. 읽기가 저장소에서 값을 꺼낸 뒤 늦게 돌아오는 순서를 만든다.
private actor ReadGate {
  private var held: Set<CalendarDate> = []
  private var hasParked: Set<CalendarDate> = []
  private var parked: [CalendarDate: CheckedContinuation<Void, Never>] = [:]
  private var arrivals: [CalendarDate: CheckedContinuation<Void, Never>] = [:]

  /// 이 날짜를 읽는 호출을 `release`까지 붙든다.
  func hold(_ date: CalendarDate) { held.insert(date) }

  /// 읽기가 지나간다. 붙들린 날짜면 풀어 줄 때까지 선다.
  func pass(_ date: CalendarDate) async {
    guard held.contains(date) else { return }
    hasParked.insert(date)
    arrivals.removeValue(forKey: date)?.resume()
    await withCheckedContinuation { parked[date] = $0 }
  }

  /// 그 날짜의 읽기가 문 앞에 설 때까지 기다린다.
  func waitUntilParked(_ date: CalendarDate) async {
    if hasParked.contains(date) { return }
    await withCheckedContinuation { arrivals[date] = $0 }
  }

  /// 붙든 읽기를 놓는다. 이 날짜의 뒤따르는 읽기는 그냥 지나간다.
  func release(_ date: CalendarDate) {
    held.remove(date)
    parked.removeValue(forKey: date)?.resume()
  }
}

/// `InMemoryStore`를 감싸 `fetchTodos`의 첫 날짜(읽는 날)로 읽기를 붙들고, 읽기 횟수를 센다(테스트 전용).
private final class GatedStore: LocalStore {
  private struct Counts {
    var fetchAll = 0
    var fetchTodos = 0
    var failsReads = false
  }

  private let base = InMemoryStore()
  private let counts = OSAllocatedUnfairLock(initialState: Counts())
  let gate = ReadGate()

  var fetchAllCount: Int { counts.withLock { $0.fetchAll } }
  var fetchTodosCount: Int { counts.withLock { $0.fetchTodos } }

  /// 켜면 `fetchTodos`가 실패한다.
  func failReads(_ fails: Bool) { counts.withLock { $0.failsReads = fails } }

  func resetCounts() {
    counts.withLock {
      $0.fetchAll = 0
      $0.fetchTodos = 0
    }
  }

  func fetchAll() async throws -> ChangeSet {
    counts.withLock { $0.fetchAll += 1 }
    return await base.fetchAll()
  }

  func fetchReference() async throws -> ChangeSet { await base.fetchReference() }

  func fetchTodos(dates: [CalendarDate], ids: [UUID]) async throws -> [Todo] {
    let fails = counts.withLock {
      $0.fetchTodos += 1
      return $0.failsReads
    }
    if fails { throw GatedStoreError.readFailed }
    // 값을 먼저 꺼낸 뒤 붙든다: 느린 읽기가 늦게 돌아와 나중 읽기를 덮어쓰려는 순서다.
    let todos = await base.fetchTodos(dates: dates, ids: ids)
    if let target = dates.first { await gate.pass(target) }
    return todos
  }

  func saveLocal(_ changes: ChangeSet) async throws { await base.saveLocal(changes) }
  func pending(limit: Int) async throws -> ChangeSet { await base.pending(limit: limit) }
  func markPushed(_ sent: ChangeSet) async throws { await base.markPushed(sent) }
  func mergeRemote(_ changes: ChangeSet) async throws { await base.mergeRemote(changes) }
  func lastPulledSeq() async throws -> Int64 { await base.lastPulledSeq() }
  func setLastPulledSeq(_ seq: Int64) async throws { await base.setLastPulledSeq(seq) }
}

private enum GatedStoreError: Error { case readFailed }

/// 날짜를 바꾸는 사이(읽기가 끝나기 전)에 화면이 앞 날짜의 줄을 보이지 않는지 본다(`isSettled`, `shown`).
@MainActor
@Suite struct DayViewModelSettlingTests {
  private let dayA = CalendarDate(year: 2026, month: 12, day: 1)
  private let dayB = CalendarDate(year: 2026, month: 12, day: 2)
  private let dayC = CalendarDate(year: 2026, month: 12, day: 3)

  /// 세 날에 할 일을 하나씩 둔 저장소와 `dayA`를 읽은 모델. 읽기는 아직 붙들지 않는다.
  private func makeModel(
    includesPast: Bool = false
  ) async throws -> (model: DayViewModel, store: GatedStore, service: TodoService) {
    let store = GatedStore()
    let service = TodoService(store: store)
    _ = try await service.addTodo(title: "A의 일", date: dayA, categoryId: nil)
    _ = try await service.addTodo(title: "B의 일", date: dayB, categoryId: nil)
    _ = try await service.addTodo(title: "C의 일", date: dayC, categoryId: nil)
    let model = DayViewModel(service: service, date: dayA, includesPast: includesPast)
    await model.load()
    return (model, store, service)
  }

  private func titles(_ snapshot: DaySnapshot) -> [String] {
    snapshot.groups.flatMap(\.todos).map(\.title)
  }

  // MARK: A에서 B로

  /// 읽는 동안: 날짜는 B로 바뀌었고, 화면이 그릴 스냅샷은 B의 빈 스냅샷이다(A의 줄이 보이지 않는다).
  /// 읽기가 끝나면 B의 줄이 보인다.
  @Test(.timeLimit(.minutes(1)))
  func selectingADayShowsNoLinesUntilItsReadFinishes() async throws {
    let (model, store, _) = try await makeModel()
    #expect(model.isSettled)
    #expect(titles(model.shown) == ["A의 일"])

    await store.gate.hold(dayB)
    let selecting = Task { await model.select(dayB) }
    await store.gate.waitUntilParked(dayB)

    #expect(model.date == dayB)
    #expect(model.isSettled == false)
    #expect(model.shown.date == dayB)
    #expect(model.shown.groups.isEmpty)
    #expect(model.shown.candidates.isEmpty)
    #expect(model.shown.totalCount == 0)
    // 안쪽 상태는 그대로다(토글 같은 쓰기가 쓰는 값이라 건드리지 않는다).
    #expect(model.snapshot.date == dayA)
    // 브리핑도 앞 날짜의 줄을 세지 않는다.
    #expect(model.briefing.totalCount == 0)
    #expect(model.briefing.remaining.isEmpty)

    await store.gate.release(dayB)
    await selecting.value

    #expect(model.isSettled)
    #expect(model.shown.date == dayB)
    #expect(titles(model.shown) == ["B의 일"])
    #expect(model.shown == model.snapshot)
    #expect(model.errorMessage == nil)
  }

  /// 읽는 동안 다시 같은 날을 읽어도(쓰기 뒤 다시 읽기) 날짜가 같으면 settled를 흔들지 않는다.
  @Test func reloadingTheSameDayStaysSettled() async throws {
    let (model, _, service) = try await makeModel()
    _ = try await service.addTodo(title: "또 하나", date: dayA, categoryId: nil)

    await model.load()

    #expect(model.isSettled)
    #expect(titles(model.shown) == ["A의 일", "또 하나"])
  }

  // MARK: B에서 C로 빠르게

  enum ReleaseOrder: CaseIterable, CustomTestStringConvertible {
    case bFirst
    case cFirst

    var testDescription: String {
      switch self {
      case .bFirst: "B를 먼저 놓는다"
      case .cFirst: "C를 먼저 놓는다(B는 늦게 돌아온다)"
      }
    }
  }

  /// B를 읽는 중에 C를 고른다. 어느 읽기가 먼저 끝나도 마지막에는 C가 보이고, B의 줄은 한 번도 C 아래에 보이지 않는다.
  @Test(.timeLimit(.minutes(1)), arguments: ReleaseOrder.allCases)
  func movingOnBeforeTheReadFinishesEndsOnTheLastDay(order: ReleaseOrder) async throws {
    let (model, store, _) = try await makeModel()
    await store.gate.hold(dayB)
    await store.gate.hold(dayC)

    let selectingB = Task { await model.select(dayB) }
    await store.gate.waitUntilParked(dayB)
    let selectingC = Task { await model.select(dayC) }
    await store.gate.waitUntilParked(dayC)

    #expect(model.date == dayC)
    #expect(model.isSettled == false)
    #expect(model.shown.date == dayC)
    #expect(model.shown.groups.isEmpty)

    switch order {
    case .bFirst:
      await store.gate.release(dayB)
      await selectingB.value
      // 낡은 읽기는 버려진다: 날짜는 C이고 아직 C를 읽는 중이라 빈 채로 있다.
      #expect(model.date == dayC)
      #expect(model.isSettled == false)
      #expect(model.shown.groups.isEmpty)
      await store.gate.release(dayC)
      await selectingC.value
    case .cFirst:
      await store.gate.release(dayC)
      await selectingC.value
      #expect(model.isSettled)
      #expect(titles(model.shown) == ["C의 일"])
      // 늦게 돌아온 B가 C를 덮어쓰지 않는다.
      await store.gate.release(dayB)
      await selectingB.value
    }

    #expect(model.date == dayC)
    #expect(model.isSettled)
    #expect(model.shown.date == dayC)
    #expect(titles(model.shown) == ["C의 일"])
    #expect(model.errorMessage == nil)
  }

  // MARK: 읽기가 실패하면

  /// 읽기가 실패하면 알림 문구가 남고, 앞 날짜의 줄은 새 날짜 아래 다시 나타나지 않는다(settled가 되지 않는다).
  @Test func aFailedReadLeavesTheNewDayEmptyAndUnsettled() async throws {
    let (model, store, _) = try await makeModel()
    store.failReads(true)

    await model.select(dayB)

    #expect(model.errorMessage != nil)
    #expect(model.date == dayB)
    #expect(model.isSettled == false)
    #expect(model.shown.groups.isEmpty)

    // 다시 읽으면 돌아온다.
    store.failReads(false)
    model.dismissError()
    await model.load()
    #expect(model.isSettled)
    #expect(titles(model.shown) == ["B의 일"])
  }

  // MARK: 지난 할 일

  /// 지난 할 일(`past`)은 읽는 동안 비우지 않는다(밀린 일 행이 깜박이지 않게). 읽기가 끝나면 새 날짜 기준으로 바뀐다.
  @Test(.timeLimit(.minutes(1)))
  func pastStaysWhileTheNextDayIsRead() async throws {
    let store = GatedStore()
    let service = TodoService(store: store)
    _ = try await service.addTodo(title: "어제 못 한 일", date: dayA, categoryId: nil)
    _ = try await service.addTodo(title: "B의 일", date: dayB, categoryId: nil)
    let model = DayViewModel(service: service, date: dayB, includesPast: true)
    await model.load()
    #expect(model.past.map(\.todo.title) == ["어제 못 한 일"])

    await store.gate.hold(dayC)
    let selecting = Task { await model.select(dayC) }
    await store.gate.waitUntilParked(dayC)

    #expect(model.isSettled == false)
    #expect(model.past.map(\.todo.title) == ["어제 못 한 일"])
    #expect(model.briefing.overdue.count == 1)
    #expect(model.briefing.remaining.isEmpty)

    await store.gate.release(dayC)
    await selecting.value

    #expect(model.isSettled)
    // C 기준으로 B의 안 끝낸 일도 밀린 일이 된다.
    #expect(Set(model.past.map(\.todo.title)) == ["어제 못 한 일", "B의 일"])
  }

  // MARK: 좁게 읽기

  /// 한 번 읽을 때 저장소 전체 읽기(`fetchAll`)를 부르지 않고, 할 일은 한 번만 좁게 읽는다.
  @Test(arguments: [false, true])
  func loadReadsTheStoreOnceAndNarrowly(includesPast: Bool) async throws {
    let (model, store, _) = try await makeModel(includesPast: includesPast)
    store.resetCounts()

    await model.load()

    #expect(store.fetchAllCount == 0)
    #expect(store.fetchTodosCount == 1)
  }
}
