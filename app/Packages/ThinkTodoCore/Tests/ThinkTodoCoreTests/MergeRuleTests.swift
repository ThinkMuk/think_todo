import Foundation
import Testing

@testable import ThinkTodoCore

private func todo(updatedAt: TimeInterval, deletedAt: TimeInterval? = nil, title: String = "t") -> Todo {
  Todo(
    id: UUID(uuidString: "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b")!,
    date: CalendarDate(year: 2026, month: 12, day: 1), title: title, memo: nil, categoryId: nil,
    isDone: false, doneAt: nil, sortOrder: 0, routineId: nil,
    createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: updatedAt),
    deletedAt: deletedAt.map { Date(timeIntervalSince1970: $0) })
}

// 계약 4장 표의 다섯 줄. 한 줄씩 그 줄에서만 결과가 갈리게 만든 사례다.
@Suite struct MergeRuleTests {
  @Test func rule1NoExistingAppliesIncoming() {
    #expect(mergeDecision(existing: nil, incoming: todo(updatedAt: 10)) == .apply)
    // 수신이 삭제 상태여도 기존이 없으면 저장한다
    #expect(mergeDecision(existing: nil, incoming: todo(updatedAt: 10, deletedAt: 10)) == .apply)
  }

  @Test func rule2ExistingDeletedAlwaysWins() {
    // 수신이 더 최신이고 삭제가 아니어도 무시
    #expect(mergeDecision(existing: todo(updatedAt: 10, deletedAt: 10), incoming: todo(updatedAt: 99)) == .ignore)
    // 둘 다 삭제여도 기존 유지(3번이 아니라 2번이 먼저)
    #expect(mergeDecision(existing: todo(updatedAt: 10, deletedAt: 10), incoming: todo(updatedAt: 99, deletedAt: 99)) == .ignore)
    // 수신이 더 오래된 비삭제도 무시
    #expect(mergeDecision(existing: todo(updatedAt: 10, deletedAt: 10), incoming: todo(updatedAt: 1)) == .ignore)
  }

  @Test func rule3IncomingDeletedAppliesRegardlessOfUpdatedAt() {
    // 늦게 도착한 오래된 삭제도 이긴다
    #expect(mergeDecision(existing: todo(updatedAt: 100), incoming: todo(updatedAt: 1, deletedAt: 1)) == .apply)
    #expect(mergeDecision(existing: todo(updatedAt: 100), incoming: todo(updatedAt: 100, deletedAt: 100)) == .apply)
  }

  @Test func rule4NewerUpdatedAtApplies() {
    #expect(mergeDecision(existing: todo(updatedAt: 10), incoming: todo(updatedAt: 11)) == .apply)
    #expect(mergeDecision(existing: todo(updatedAt: 10), incoming: todo(updatedAt: 10.001)) == .apply)
  }

  @Test func rule5SameOrOlderIgnored() {
    #expect(mergeDecision(existing: todo(updatedAt: 10), incoming: todo(updatedAt: 9)) == .ignore)
    // 같은 레코드를 다시 보내면 아무것도 바뀌지 않는다(멱등)
    let record = todo(updatedAt: 10)
    #expect(mergeDecision(existing: record, incoming: record) == .ignore)
    // updatedAt이 같으면 내용이 달라도 기존 유지
    #expect(mergeDecision(existing: todo(updatedAt: 10, title: "a"), incoming: todo(updatedAt: 10, title: "b")) == .ignore)
  }

  @Test func updatedAtIsComparedAtMillisecondPrecision() {
    // 밀리초 미만 차이는 같은 값으로 본다(저장·서버와 같은 정밀도)
    #expect(mergeDecision(existing: todo(updatedAt: 10.0001), incoming: todo(updatedAt: 10.0009)) == .ignore)
  }

  @Test func appliesToEveryRecordType() {
    let now = Date(timeIntervalSince1970: 100)
    let later = Date(timeIntervalSince1970: 200)
    let category = Category(id: UUID(), name: "n", color: "#F2C94C", sortOrder: 0, createdAt: now, updatedAt: now)
    var newer = category
    newer.updatedAt = later
    #expect(mergeDecision(existing: category, incoming: newer) == .apply)
    #expect(mergeDecision(existing: newer, incoming: category) == .ignore)

    let skip = RoutineSkip(id: UUID(), routineId: UUID(), date: CalendarDate(year: 2026, month: 12, day: 1), createdAt: now, updatedAt: now)
    var deleted = skip
    deleted.deletedAt = now
    #expect(mergeDecision(existing: skip, incoming: deleted) == .apply)
    #expect(mergeDecision(existing: deleted, incoming: skip) == .ignore)
  }
}
