import Foundation
import Testing
import ThinkTodoPersistence

@testable import ThinkTodoCore

// 계약 테스트(LocalStoreContractTests)가 InMemoryStore와 같은 동작인지를 본다.
// 여기서는 SwiftData에만 있는 것, 곧 파일에 저장했다가 다시 여는 경로와 메모리 저장소끼리의 독립을 본다.

// 밀리초 단위로 어긋나지 않는 시각.
private func at(_ millis: Int) -> Date {
  Date(timeIntervalSince1970: Double(1_800_000_000_000 + millis) / 1000)
}

private let day = CalendarDate(year: 2026, month: 12, day: 1)

private func uuid(_ n: Int) -> UUID {
  UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", n))!
}

private func todo(
  _ n: Int, title: String = "t", memo: String? = nil, updatedAt: Date, deletedAt: Date? = nil
) -> Todo {
  Todo(
    id: uuid(100 + n), date: day, title: title, memo: memo, categoryId: nil, isDone: false, doneAt: nil,
    sortOrder: n, routineId: nil, createdAt: at(0), updatedAt: updatedAt, deletedAt: deletedAt)
}

/// 테스트마다 따로 쓰는 임시 폴더. 저장소가 폴더를 만든다(파일 경로의 상위 폴더가 없어도 열린다).
private struct TempStoreLocation {
  let directory = FileManager.default.temporaryDirectory
    .appendingPathComponent("ThinkTodoPersistenceTests-\(UUID().uuidString)", isDirectory: true)
  var url: URL { directory.appendingPathComponent("nested", isDirectory: true).appendingPathComponent("store.sqlite") }
  func remove() { try? FileManager.default.removeItem(at: directory) }
}

@Suite struct SwiftDataStoreTests {
  @Test func dataSurvivesReopen() async throws {
    let location = TempStoreLocation()
    defer { location.remove() }

    // 밀리초가 0이 아닌 값, 선택 필드를 채운 것/비운 것, 삭제 표시, 미전송/전송 완료가 모두 섞이게 넣는다.
    let category = ThinkTodoCore.Category(
      id: uuid(1), name: "공부", color: "#F2C94C", sortOrder: 2, createdAt: at(11), updatedAt: at(349))
    let pendingTodo = todo(1, title: "미전송 😀", memo: "메모", updatedAt: at(349))
    let pushedTodo = todo(2, title: "전송 완료", updatedAt: at(7))
    let remoteTodo = todo(3, title: "서버에서 받음", updatedAt: at(999))
    let deletedTodo = todo(4, title: "삭제", updatedAt: at(5), deletedAt: at(5))
    let routine = Routine(
      id: uuid(201), title: "운동", memo: nil, categoryId: uuid(1), weekdays: [1, 3, 5, 7], startDate: day,
      sortOrder: 0, isActive: false, createdAt: at(1), updatedAt: at(2))
    let skip = RoutineSkip(id: uuid(301), routineId: uuid(201), date: day, createdAt: at(3), updatedAt: at(4))

    do {
      let store = try SwiftDataStore(url: location.url)
      try await store.saveLocal(
        ChangeSet(
          categories: [category], todos: [pendingTodo, pushedTodo, deletedTodo], routines: [routine],
          routineSkips: [skip]))
      try await store.markPushed(ChangeSet(todos: [pushedTodo]))
      try await store.mergeRemote(ChangeSet(todos: [remoteTodo]))
      try await store.setLastPulledSeq(5_000_000_000)
    }  // 저장소를 닫는다.

    let reopened = try SwiftDataStore(url: location.url)
    let all = try await reopened.fetchAll()
    #expect(all.categories == [category])
    #expect(Set(all.todos.map(\.id)) == Set([pendingTodo, pushedTodo, remoteTodo, deletedTodo].map(\.id)))
    for expected in [pendingTodo, pushedTodo, remoteTodo, deletedTodo] {
      #expect(all.todos.first { $0.id == expected.id } == expected, "\(expected.title)")
    }
    #expect(all.routines == [routine])
    #expect(all.routineSkips == [skip])

    // 미전송 표시도 그대로다: 전송 완료한 것과 서버에서 받은 것은 없고, 나머지는 남아 있다.
    let pending = try await reopened.pending(limit: 100)
    #expect(Set(pending.todos.map(\.id)) == Set([pendingTodo, deletedTodo].map(\.id)))
    #expect(pending.categories == [category])
    #expect(pending.routines == [routine])
    #expect(pending.routineSkips == [skip])
    #expect(try await reopened.lastPulledSeq() == 5_000_000_000)

    // 다시 연 뒤에도 병합·갱신 규칙이 저장된 값을 기준으로 동작한다.
    try await reopened.saveLocal(ChangeSet(todos: [todo(1, title: "다시 수정", updatedAt: at(349))]))
    #expect(try await reopened.fetchAll().todos.first { $0.id == pendingTodo.id }?.updatedAt == at(350))
    try await reopened.mergeRemote(ChangeSet(todos: [todo(4, title: "되살리기", updatedAt: at(9_999))]))
    #expect(try await reopened.fetchAll().todos.first { $0.id == deletedTodo.id } == deletedTodo)
  }

  @Test func reopenedFileKeepsClearedPendingFlags() async throws {
    let location = TempStoreLocation()
    defer { location.remove() }
    let record = todo(1, updatedAt: at(1))

    do {
      let store = try SwiftDataStore(url: location.url)
      try await store.saveLocal(ChangeSet(todos: [record]))
      try await store.markPushed(ChangeSet(todos: [record]))
      #expect(try await store.pending(limit: 10).isEmpty)
    }

    let reopened = try SwiftDataStore(url: location.url)
    #expect(try await reopened.pending(limit: 10).isEmpty)
    #expect(try await reopened.fetchAll().todos == [record])
    #expect(try await reopened.lastPulledSeq() == 0)
  }

  @Test func lastPulledSeqResetToZeroSurvivesReopen() async throws {
    let location = TempStoreLocation()
    defer { location.remove() }

    do {
      let store = try SwiftDataStore(url: location.url)
      try await store.setLastPulledSeq(5_000_000_000)
      try await store.setLastPulledSeq(0)
    }

    let reopened = try SwiftDataStore(url: location.url)
    #expect(try await reopened.lastPulledSeq() == 0)
  }

  @Test func memoryStoresDoNotShareData() async throws {
    let first = try SwiftDataStore(url: nil)
    let second = try SwiftDataStore(url: nil)
    try await first.saveLocal(ChangeSet(todos: [todo(1, updatedAt: at(1))]))
    try await first.setLastPulledSeq(7)

    #expect(try await second.fetchAll().isEmpty)
    #expect(try await second.pending(limit: 10).isEmpty)
    #expect(try await second.lastPulledSeq() == 0)
    #expect(try await first.fetchAll().todos.count == 1)
  }

  @Test func concurrentSavesAllLand() async throws {
    let store = try SwiftDataStore(url: nil)
    try await withThrowingTaskGroup(of: Void.self) { group in
      for n in 1...60 {
        group.addTask { try await store.saveLocal(ChangeSet(todos: [todo(n, updatedAt: at(n))])) }
      }
      try await group.waitForAll()
    }
    #expect(try await store.fetchAll().todos.count == 60)
    #expect(try await store.pending(limit: 1_000).todos.count == 60)
  }

  @Test func largeBatchesRoundTrip() async throws {
    // 한 번에 많이 넣고 읽어도(id 조회를 나누어 하는 경로 포함) 빠짐없이 처리한다.
    let store = try SwiftDataStore(url: nil)
    let records = (1...1_200).map { todo($0, title: "t\($0)", updatedAt: at($0)) }
    try await store.saveLocal(ChangeSet(todos: records))
    #expect(try await store.fetchAll().todos.count == 1_200)

    let batch = try await store.pending(limit: 500)
    #expect(batch.count == 500)
    #expect(batch.todos.map(\.updatedAt) == records.prefix(500).map(\.updatedAt))  // 오래된 것부터

    try await store.markPushed(ChangeSet(todos: records))
    #expect(try await store.pending(limit: 5_000).isEmpty)

    let newer = records.map { todo($0.sortOrder, title: "remote", updatedAt: at(10_000 + $0.sortOrder)) }
    try await store.mergeRemote(ChangeSet(todos: newer))
    let all = try await store.fetchAll().todos
    #expect(all.count == 1_200)
    #expect(all.allSatisfy { $0.title == "remote" })
    #expect(try await store.pending(limit: 5_000).isEmpty)
  }

  // MARK: - 좁힌 읽기

  @Test func dayViewMatchesTheSeparateReadsOnAFileStore() async throws {
    // `TodoServiceTests`의 비교를 진짜 SwiftData 파일 저장소에서 한 번 더 본다(SQL 거르기와 나눠 읽기 경로).
    let location = TempStoreLocation()
    defer { location.remove() }
    let seedStore = try SwiftDataStore(url: location.url)
    let seeded = TodoService(store: seedStore, now: { at(0) })

    let a = ThinkTodoCore.Category(
      id: uuid(1), name: "A", color: "#F2C94C", sortOrder: 1, createdAt: at(0), updatedAt: at(0))
    let gone = ThinkTodoCore.Category(
      id: uuid(2), name: "B", color: "#2F80ED", sortOrder: 2, createdAt: at(0), updatedAt: at(0))
    try await seeded.save(category: a)
    try await seeded.save(category: gone)
    try await seeded.delete(category: gone.id)
    var added: [Todo] = []
    for (offset, categoryId) in [
      (0, a.id), (0, gone.id), (0, nil), (-1, a.id), (-5, nil), (-14, a.id), (-15, a.id), (-30, nil), (2, a.id),
    ] {
      added.append(
        try await seeded.addTodo(title: "t\(offset)", date: day.adding(days: offset), categoryId: categoryId))
    }
    try await seeded.toggleDone(added[0].id)
    try await seeded.delete(todo: added[3].id)
    // 모르는 카테고리를 가리키는 할 일.
    let stray = Todo(
      id: uuid(150), date: day, title: "모름", memo: nil, categoryId: uuid(77), isDone: false, doneAt: nil,
      sortOrder: 0, routineId: nil, createdAt: at(1), updatedAt: at(1))
    try await seedStore.saveLocal(ChangeSet(todos: [stray]))

    let everyday = Routine(
      id: uuid(201), title: "매일", memo: nil, categoryId: nil, weekdays: Array(1...7),
      startDate: day.adding(days: -30), sortOrder: 1, isActive: true, createdAt: at(0), updatedAt: at(0))
    let tuesdays = Routine(
      id: uuid(202), title: "화요일", memo: nil, categoryId: a.id, weekdays: [2],
      startDate: day.adding(days: -30), sortOrder: 2, isActive: true, createdAt: at(0), updatedAt: at(0))
    let mondays = Routine(
      id: uuid(203), title: "월요일", memo: nil, categoryId: nil, weekdays: [1],
      startDate: day.adding(days: -30), sortOrder: 3, isActive: true, createdAt: at(0), updatedAt: at(0))
    for routine in [everyday, tuesdays, mondays] { try await seeded.save(routine: routine) }
    let postponed = try await seeded.accept(routine: everyday, on: day)
    try await seeded.postpone(postponed.id, to: day.adding(days: 3))
    let deleted = try await seeded.accept(routine: tuesdays, on: day.adding(days: -7))
    try await seeded.delete(todo: deleted.id)
    try await seeded.skip(routine: mondays, on: day.adding(days: -1))
    try await seeded.skip(routine: everyday, on: day.adding(days: 1))

    // 새 인스턴스로 다시 열어 읽는다(저장할 때 쓴 컨텍스트의 객체가 읽기를 가리지 않게).
    let service = TodoService(store: try SwiftDataStore(url: location.url), now: { at(0) })
    for date in [day, day.adding(days: -1), day.adding(days: -7), day.adding(days: 1), day.adding(days: 3)] {
      for pastDays in [nil, 1, 14] as [Int?] {
        let view = try await service.dayView(date, pastDays: pastDays)
        #expect(view.snapshot == (try await service.day(date)))
        #expect(view.categories == (try await service.categories()))
        var expectedPast: [PastTodo] = []
        if let pastDays { expectedPast = try await service.pastTodos(before: date, days: pastDays) }
        #expect(view.past == expectedPast)
      }
    }
    // 비교가 빈 값끼리의 일치가 아님을 확인한다.
    let view = try await service.dayView(day, pastDays: 14)
    #expect(view.snapshot.totalCount == 4)
    #expect(view.snapshot.candidates.map(\.id) == [tuesdays.id])
    #expect(!view.past.isEmpty)
  }

  // MARK: - 같은 파일을 연 다른 인스턴스(위젯 프로세스)의 쓰기

  // iOS에서는 앱과 위젯 확장이 같은 SQLite 파일을 각자 `SwiftDataStore`로 연다. 여기서는 한 프로세스 안에서
  // 컨테이너 둘을 열어 그 상황을 흉내 낸다. 실제 두 프로세스와 같지는 않다(프로세스 사이에서는 파일 잠금과
  // 파일 시스템 알림이 끼지만, 컨텍스트가 낡은 객체를 붙잡는 문제는 컨테이너가 둘이면 같은 방식으로 나타난다).

  /// 위젯의 체크 버튼이 하는 일과 같은 경로: 읽고, 완료로 바꾸고, `saveLocal`로 저장한다(미전송 표시가 붙는다).
  private func markDone(_ store: SwiftDataStore, _ id: UUID) async throws {
    var record = try #require(await store.fetchAll().todos.first { $0.id == id })
    record.isDone = true
    record.doneAt = at(5_000)
    try await store.saveLocal(ChangeSet(todos: [record]))
  }

  @Test func longLivedInstanceSeesWritesOfAnotherInstanceOnTheSameFile() async throws {
    let location = TempStoreLocation()
    defer { location.remove() }
    let app = try SwiftDataStore(url: location.url)
    let widget = try SwiftDataStore(url: location.url)
    let record = todo(1, updatedAt: at(1))
    try await app.saveLocal(ChangeSet(todos: [record]))
    #expect(try await app.fetchAll().todos.map(\.isDone) == [false])  // 앱이 한 번 읽어 둔다

    try await markDone(widget, record.id)

    // 쓴 쪽 말고 파일을 새로 연 인스턴스에도 보이는 값이다(위젯의 쓰기가 실제로 저장되었다는 뜻).
    let fresh = try SwiftDataStore(url: location.url)
    #expect(try await fresh.fetchAll().todos.map(\.isDone) == [true])
    // 오래 사는 앱 인스턴스도 같은 값을 읽어야 한다.
    #expect(try await app.fetchAll().todos.map(\.isDone) == [true])
    #expect(try await app.pending(limit: 10).todos.map(\.isDone) == [true])
  }

  @Test func staleMarkPushedDoesNotClearPendingFlagLeftByAnotherInstance() async throws {
    let location = TempStoreLocation()
    defer { location.remove() }
    let app = try SwiftDataStore(url: location.url)
    let widget = try SwiftDataStore(url: location.url)
    let record = todo(1, updatedAt: at(1))
    try await app.saveLocal(ChangeSet(todos: [record]))
    let sent = try await app.pending(limit: 10)  // 앱이 서버로 보내려고 읽은 값(오래된 updatedAt)
    #expect(sent.todos.count == 1)

    // 보내는 사이에 위젯이 같은 할 일을 완료로 바꾼다.
    try await markDone(widget, record.id)
    try await app.markPushed(sent)

    // 보낸 값은 낡았으므로 위젯의 변경은 미전송으로 남아야 한다.
    let fresh = try SwiftDataStore(url: location.url)
    let pending = try await fresh.pending(limit: 10)
    #expect(pending.todos.map(\.id) == [record.id])
    #expect(pending.todos.map(\.isDone) == [true])
    #expect(try await app.pending(limit: 10).todos.map(\.isDone) == [true])
  }

  @Test func savingAnotherRecordOnStaleDataKeepsAnotherInstancesChange() async throws {
    let location = TempStoreLocation()
    defer { location.remove() }
    let app = try SwiftDataStore(url: location.url)
    let widget = try SwiftDataStore(url: location.url)
    let record = todo(1, updatedAt: at(1))
    try await app.saveLocal(ChangeSet(todos: [record]))
    try await app.markPushed(ChangeSet(todos: [try #require(await app.fetchAll().todos.first)]))
    #expect(try await app.pending(limit: 10).isEmpty)

    try await markDone(widget, record.id)
    // 앱은 위젯의 변경을 모르는 채로 다른 할 일을 저장하고 전송 완료 처리한다.
    let other = todo(2, updatedAt: at(2))
    try await app.saveLocal(ChangeSet(todos: [other]))
    try await app.markPushed(ChangeSet(todos: [try #require(await app.fetchAll().todos.first { $0.id == other.id })]))

    let fresh = try SwiftDataStore(url: location.url)
    let all = try await fresh.fetchAll().todos
    #expect(all.first { $0.id == record.id }?.isDone == true)
    #expect(all.first { $0.id == other.id }?.isDone == false)
    #expect(try await fresh.pending(limit: 10).todos.map(\.id) == [record.id], "위젯의 변경만 미전송으로 남는다")
    #expect(try await app.fetchAll().todos.first { $0.id == record.id }?.isDone == true)
  }

  @Test func pendingQueryFindsRecordAnotherInstanceMarkedPendingAgain() async throws {
    let location = TempStoreLocation()
    defer { location.remove() }
    let app = try SwiftDataStore(url: location.url)
    let widget = try SwiftDataStore(url: location.url)
    let record = todo(1, updatedAt: at(1))
    try await app.saveLocal(ChangeSet(todos: [record]))
    try await app.markPushed(ChangeSet(todos: [try #require(await app.fetchAll().todos.first)]))
    #expect(try await app.pending(limit: 10).isEmpty)

    try await markDone(widget, record.id)

    // 앱이 "전송 완료"로 알던 레코드를 위젯이 미전송으로 바꿨다: 앱의 미전송 조회에 잡혀야 한다.
    #expect(try await app.pending(limit: 10).todos.map(\.id) == [record.id])
  }

  // MARK: - 읽을 수 없는 레코드

  /// 연도 10240은 계약(0001~9999) 밖이라 저장은 되지만 `YYYY-MM-DD`로 되살릴 수 없다.
  private static let farFuture = CalendarDate(year: 10_240, month: 5, day: 1)

  private static func records(unreadable: Bool) -> ChangeSet {
    let date = unreadable ? farFuture : day
    let offset = unreadable ? 50 : 0
    return ChangeSet(
      todos: [
        Todo(
          id: uuid(100 + offset), date: date, title: "할 일", memo: nil, categoryId: nil, isDone: false,
          doneAt: nil, sortOrder: 1, routineId: nil, createdAt: at(0), updatedAt: at(10))
      ],
      routines: [
        Routine(
          id: uuid(200 + offset), title: "운동", memo: nil, categoryId: nil, weekdays: [1, 2], startDate: date,
          sortOrder: 1, isActive: true, createdAt: at(0), updatedAt: at(10))
      ],
      routineSkips: [
        RoutineSkip(
          id: uuid(300 + offset), routineId: uuid(200), date: date, createdAt: at(0), updatedAt: at(10))
      ])
  }

  @Test func unreadableRecordsAreSkippedInsteadOfFailingEveryRead() async throws {
    let store = try SwiftDataStore(url: nil)
    let good = Self.records(unreadable: false)
    let bad = Self.records(unreadable: true)
    let category = ThinkTodoCore.Category(
      id: uuid(1), name: "공부", color: "#F2C94C", sortOrder: 0, createdAt: at(0), updatedAt: at(1))
    var readable = good
    readable.categories = [category]
    var all = readable
    all.todos += bad.todos
    all.routines += bad.routines
    all.routineSkips += bad.routineSkips
    try await store.saveLocal(all)

    // 읽을 수 없는 레코드가 종류마다 하나씩 있어도 읽기는 던지지 않고, 읽을 수 있는 것만 돌려준다.
    let fetched = try await store.fetchAll()
    #expect(fetched.categories == [category])
    #expect(fetched.todos == good.todos)
    #expect(fetched.routines == good.routines)
    #expect(fetched.routineSkips == good.routineSkips)
    let pending = try await store.pending(limit: 100)
    #expect(pending.todos == good.todos)
    #expect(pending.routines == good.routines)
    #expect(pending.routineSkips == good.routineSkips)

    // 어떤 레코드가 빠졌는지는 진단으로 볼 수 있다.
    let expectedIDs = (bad.todos.map(\.id) + bad.routines.map(\.id) + bad.routineSkips.map(\.id))
      .sorted { $0.uuidString < $1.uuidString }
    #expect(try await store.unreadableRecordIDs() == expectedIDs)

    // 나머지 레코드는 평소대로 동작한다.
    try await store.markPushed(readable)
    #expect(try await store.pending(limit: 100).isEmpty)
    let remote = todo(7, title: "서버에서 받음", updatedAt: at(500))
    try await store.mergeRemote(ChangeSet(todos: [remote]))
    #expect(try await store.fetchAll().todos.contains(remote))
    // 같은 읽기를 되풀이해도 결과가 같다.
    #expect(try await store.fetchAll().todos.count == 2)
  }

  @Test func unreadableRecordsStaySkippedAfterReopen() async throws {
    let location = TempStoreLocation()
    defer { location.remove() }
    let good = todo(1, updatedAt: at(1))

    do {
      let store = try SwiftDataStore(url: location.url)
      try await store.saveLocal(ChangeSet(todos: [good] + Self.records(unreadable: true).todos))
    }

    let reopened = try SwiftDataStore(url: location.url)
    #expect(try await reopened.fetchAll().todos == [good])
    #expect(try await reopened.pending(limit: 10).todos == [good])
    #expect(try await reopened.unreadableRecordIDs() == Self.records(unreadable: true).todos.map(\.id))
  }

  @Test func storeWithoutUnreadableRecordsReportsNone() async throws {
    let store = try SwiftDataStore(url: nil)
    try await store.saveLocal(ChangeSet(todos: [todo(1, updatedAt: at(1))]))
    #expect(try await store.unreadableRecordIDs().isEmpty)
  }
}
