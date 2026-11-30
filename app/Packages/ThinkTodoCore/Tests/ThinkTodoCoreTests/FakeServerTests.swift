import Foundation
import Testing

@testable import ThinkTodoCore

// `FakeServer`는 엔진 테스트의 기준이라, 계약 4·5장을 제대로 따르는지 따로 확인해 둔다.

private func at(_ millis: Int) -> Date {
  Date(timeIntervalSince1970: Double(1_800_000_000_000 + millis) / 1000)
}

private func uuid(_ n: Int) -> UUID {
  UUID(uuidString: "00000000-0000-4000-8000-" + String(format: "%012d", n))!
}

private let day = CalendarDate(year: 2026, month: 12, day: 1)

private func todo(
  _ n: Int, title: String = "할 일", updatedAt: Int = 0, deleted: Bool = false
) -> Todo {
  Todo(
    id: uuid(n), date: day, title: title, memo: nil, categoryId: nil, isDone: false, doneAt: nil,
    sortOrder: n, routineId: nil, createdAt: at(0), updatedAt: at(updatedAt),
    deletedAt: deleted ? at(updatedAt) : nil)
}

private func category(_ n: Int, updatedAt: Int = 0) -> ThinkTodoCore.Category {
  ThinkTodoCore.Category(
    id: uuid(100 + n), name: "분류", color: "#FF8800", sortOrder: n, createdAt: at(0),
    updatedAt: at(updatedAt))
}

@Suite struct FakeServerTests {
  // MARK: - 계약 4장 병합 표

  @Test func firstRecordIsApplied() async throws {
    let server = FakeServer()
    let result = try await server.push(ChangeSet(todos: [todo(1)]))

    #expect(result.results.map(\.status) == [.applied])
    #expect(result.rejected.isEmpty)
    #expect(result.serverSeq == 1)
    #expect(await server.records().todos.map(\.id) == [uuid(1)])
  }

  @Test func laterUpdatedAtReplacesExisting() async throws {
    let server = FakeServer()
    _ = try await server.push(ChangeSet(todos: [todo(1, title: "v1", updatedAt: 1000)]))
    let result = try await server.push(ChangeSet(todos: [todo(1, title: "v2", updatedAt: 2000)]))

    #expect(result.results.map(\.status) == [.applied])
    #expect(await server.records().todos.first?.title == "v2")
  }

  @Test(arguments: [1000, 500])
  func equalOrOlderUpdatedAtKeepsExisting(incomingUpdatedAt: Int) async throws {
    let server = FakeServer()
    let existing = todo(1, title: "서버", updatedAt: 1000)
    _ = try await server.push(ChangeSet(todos: [existing]))
    let result = try await server.push(
      ChangeSet(todos: [todo(1, title: "수신", updatedAt: incomingUpdatedAt)]))

    #expect(result.results.map(\.status) == [.ignored])
    // 서버가 유지한 쪽이 rejected로 돌아온다.
    #expect(result.rejected.todos == [existing])
    #expect(await server.records().todos == [existing])
  }

  @Test func updatedAtIsComparedByTruncatedMillisNotRounded() async throws {
    let server = FakeServer()
    let existing = todo(1, title: "서버", updatedAt: 1000)
    _ = try await server.push(ChangeSet(todos: [existing]))

    // 밀리초 아래 0.9ms만큼 더 늦은 시각: 서버는 밀리초 미만을 버리므로 같은 시각이다(반올림하면 더 늦다고 본다).
    var sameMillis = todo(1, title: "수신", updatedAt: 1000)
    sameMillis.updatedAt = Date(
      timeIntervalSince1970: existing.updatedAt.timeIntervalSince1970 + 0.0009)
    let ignored = try await server.push(ChangeSet(todos: [sameMillis]))
    #expect(ignored.results.map(\.status) == [.ignored])
    #expect(await server.records().todos == [existing])

    // 1ms 늦으면 적용된다.
    let applied = try await server.push(ChangeSet(todos: [todo(1, title: "수신", updatedAt: 1001)]))
    #expect(applied.results.map(\.status) == [.applied])
  }

  @Test func incomingTombstoneWinsRegardlessOfUpdatedAt() async throws {
    let server = FakeServer()
    _ = try await server.push(ChangeSet(todos: [todo(1, title: "서버", updatedAt: 5000)]))
    // 삭제 표시가 더 이른 updatedAt을 가져도 저장된다(3번).
    let result = try await server.push(ChangeSet(todos: [todo(1, updatedAt: 100, deleted: true)]))

    #expect(result.results.map(\.status) == [.applied])
    #expect(await server.records().todos.first?.deletedAt != nil)
  }

  @Test func existingTombstoneIsNeverReplaced() async throws {
    let server = FakeServer()
    let tombstone = todo(1, updatedAt: 1000, deleted: true)
    _ = try await server.push(ChangeSet(todos: [tombstone]))
    // 더 늦은 updatedAt이어도, 삭제 표시가 또 와도 기존을 유지한다(2번).
    let result = try await server.push(
      ChangeSet(todos: [todo(1, title: "되살리기", updatedAt: 9000), todo(1, updatedAt: 9500, deleted: true)]))

    #expect(result.results.map(\.status) == [.ignored, .ignored])
    #expect(result.rejected.todos == [tombstone, tombstone])
    #expect(await server.records().todos == [tombstone])
  }

  // MARK: - serverSeq

  @Test func serverSeqIncreasesOnlyWhenApplied() async throws {
    let server = FakeServer()
    _ = try await server.push(
      ChangeSet(categories: [category(1)], todos: [todo(1, updatedAt: 1000), todo(2)]))
    #expect(await server.serverSeq == 3)

    // 둘 다 무시되는 push: 번호가 그대로다.
    let ignored = try await server.push(
      ChangeSet(todos: [todo(1, updatedAt: 1000), todo(2, updatedAt: 0)]))
    #expect(ignored.results.map(\.status) == [.ignored, .ignored])
    #expect(ignored.serverSeq == 3)
    #expect(await server.serverSeq == 3)

    // 적용된 하나만 번호를 올린다.
    let mixed = try await server.push(
      ChangeSet(todos: [todo(1, updatedAt: 1000), todo(2, title: "새 값", updatedAt: 2000)]))
    #expect(mixed.results.map(\.status) == [.ignored, .applied])
    #expect(mixed.serverSeq == 4)
  }

  // MARK: - push 응답

  @Test func resultsKeepSentOrderAcrossTypes() async throws {
    let server = FakeServer()
    let routine = Routine(
      id: uuid(200), title: "운동", memo: nil, categoryId: nil, weekdays: [1], startDate: day,
      sortOrder: 1, isActive: true, createdAt: at(0), updatedAt: at(0))
    let skip = RoutineSkip(
      id: uuid(300), routineId: routine.id, date: day, createdAt: at(0), updatedAt: at(0))
    let result = try await server.push(
      ChangeSet(
        categories: [category(1)], todos: [todo(2), todo(1)], routines: [routine],
        routineSkips: [skip]))

    // 종류는 categories, todos, routines, routineSkips 순서이고, 같은 종류 안에서는 보낸 순서다.
    #expect(result.results.map(\.type) == [.category, .todo, .todo, .routine, .routineSkip])
    #expect(result.results.map(\.id) == [uuid(101), uuid(2), uuid(1), uuid(200), uuid(300)])
  }

  @Test func moreThan500RecordsAreRejectedAndNothingIsStored() async throws {
    let server = FakeServer()
    let tooMany = ChangeSet(todos: (1...501).map { todo($0) })

    await #expect(throws: APIError.server(status: 400)) { try await server.push(tooMany) }
    #expect(await server.records().isEmpty)
    #expect(await server.serverSeq == 0)

    // 500개는 받는다.
    let limit = ChangeSet(todos: (1...500).map { todo($0) })
    let result = try await server.push(limit)
    #expect(result.results.count == 500)
    #expect(await server.serverSeq == 500)
  }

  // MARK: - pull

  @Test func pullReturnsAscendingPagesWithNextSeqAndHasMore() async throws {
    let server = FakeServer()
    for n in 1...5 { _ = try await server.push(ChangeSet(todos: [todo(n)])) }

    let first = try await server.pull(since: 0, limit: 2)
    #expect(first.changes.todos.map(\.id) == [uuid(1), uuid(2)])
    #expect(first.nextSeq == 2)
    #expect(first.hasMore)

    let second = try await server.pull(since: first.nextSeq, limit: 2)
    #expect(second.changes.todos.map(\.id) == [uuid(3), uuid(4)])
    #expect(second.nextSeq == 4)
    #expect(second.hasMore)

    let last = try await server.pull(since: second.nextSeq, limit: 2)
    #expect(last.changes.todos.map(\.id) == [uuid(5)])
    #expect(last.nextSeq == 5)
    #expect(!last.hasMore)
  }

  @Test func pullOrdersAcrossTypesBySeqAndShowsLatestVersionOnly() async throws {
    let server = FakeServer()
    _ = try await server.push(ChangeSet(todos: [todo(1, title: "v1", updatedAt: 1000)]))  // seq 1
    _ = try await server.push(ChangeSet(categories: [category(1)]))  // seq 2
    _ = try await server.push(ChangeSet(todos: [todo(1, title: "v2", updatedAt: 2000)]))  // seq 3

    let page = try await server.pull(since: 0, limit: 10)
    // 레코드는 마지막으로 적용된 번호 하나만 가진다: todo(1)은 번호 3으로만 보인다.
    #expect(page.changes.categories.map(\.id) == [uuid(101)])
    #expect(page.changes.todos.map(\.title) == ["v2"])
    #expect(page.nextSeq == 3)
    #expect(!page.hasMore)

    // 번호 2 이후에는 번호 3인 todo만 남는다.
    let after = try await server.pull(since: 2, limit: 10)
    #expect(after.changes.categories.isEmpty)
    #expect(after.changes.todos.map(\.title) == ["v2"])
  }

  @Test func pullIncludesTombstones() async throws {
    let server = FakeServer()
    _ = try await server.push(ChangeSet(todos: [todo(1, updatedAt: 1000)]))
    _ = try await server.push(ChangeSet(todos: [todo(1, updatedAt: 2000, deleted: true)]))

    let page = try await server.pull(since: 1, limit: 10)
    #expect(page.changes.todos.count == 1)
    #expect(page.changes.todos.first?.deletedAt != nil)
    #expect(page.nextSeq == 2)
  }

  @Test func pullWithNothingNewKeepsSince() async throws {
    let server = FakeServer()
    _ = try await server.push(ChangeSet(todos: [todo(1)]))

    let page = try await server.pull(since: 1, limit: 10)
    #expect(page.changes.isEmpty)
    #expect(page.nextSeq == 1)
    #expect(!page.hasMore)
  }

  @Test func pullRejectsNegativeSinceAndNonPositiveLimitWith400() async throws {
    let server = FakeServer()
    _ = try await server.push(ChangeSet(todos: [todo(1)]))

    // 계약 5장: 고쳐서 받아 주지 않고 400이다. 요청은 기록에 남는다.
    await #expect(throws: APIError.server(status: 400)) { try await server.pull(since: -1, limit: 10) }
    await #expect(throws: APIError.server(status: 400)) { try await server.pull(since: 0, limit: 0) }
    await #expect(throws: APIError.server(status: 400)) { try await server.pull(since: 0, limit: -5) }
    #expect(await server.pullLog.count == 3)

    // 경계값은 받는다.
    let page = try await server.pull(since: 0, limit: 1)
    #expect(page.changes.todos.map(\.id) == [uuid(1)])
  }

  // MARK: - 실패 주입

  @Test func failNextPushFailsOnceAndStoresNothingUnlessAfterApplying() async throws {
    let server = FakeServer()
    await server.failNextPush(APIError.offline)
    await #expect(throws: APIError.offline) { try await server.push(ChangeSet(todos: [todo(1)])) }
    #expect(await server.records().isEmpty)

    // 응답만 잃는 경우: 서버는 이미 적용했다.
    await server.failNextPush(APIError.offline, afterApplying: true)
    await #expect(throws: APIError.offline) { try await server.push(ChangeSet(todos: [todo(1)])) }
    #expect(await server.records().todos.map(\.id) == [uuid(1)])

    // 실패는 한 번뿐이다. 같은 요청을 다시 보내면 이미 적용된 레코드라 무시된다.
    let retry = try await server.push(ChangeSet(todos: [todo(1)]))
    #expect(retry.results.map(\.status) == [.ignored])
    #expect(await server.pushLog.count == 3)
  }

  @Test func failPullAfterPagesFailsOnlyTheNextCall() async throws {
    let server = FakeServer()
    _ = try await server.push(ChangeSet(todos: [todo(1)]))
    await server.failPullAfterPages(1)

    _ = try await server.pull(since: 0, limit: 10)
    await #expect(throws: APIError.offline) { try await server.pull(since: 0, limit: 10) }
    _ = try await server.pull(since: 0, limit: 10)
    #expect(await server.pullLog.count == 3)
  }

  @Test func failEveryPushFailsUntilStoppedAndStoresNothing() async throws {
    let server = FakeServer()
    await server.failEveryPush()
    for _ in 1...3 {
      await #expect(throws: APIError.server(status: 400)) {
        try await server.push(ChangeSet(todos: [todo(1)]))
      }
    }
    #expect(await server.records().isEmpty)
    #expect(await server.pushLog.count == 3)

    // pull에는 영향이 없다.
    _ = try await server.pull(since: 0, limit: 10)

    await server.stopFailingPushes()
    let result = try await server.push(ChangeSet(todos: [todo(1)]))
    #expect(result.results.map(\.status) == [.applied])
  }
}
