import Foundation
import ThinkTodoCore

/// 오늘 탭이 그릴 내용: 밀린 일 / 오늘 남은 일 / 끝낸 일 세 섹션, 루틴 후보, 맨 위 문장. 화면 없이 계산한다.
///
/// `kept`는 이번에 체크를 바꾼 할 일의 id다. 체크한 행은 그 자리에 완료 모양으로 남고, 자리 정리(`kept`를 비움) 때 옮겨진다.
/// 개수와 문장은 `kept`와 상관없이 지금 저장된 상태를 따른다(체크하면 숫자는 바로 바뀐다).
struct TodayBriefing: Equatable {
  struct Row: Equatable, Identifiable {
    let todo: Todo
    let category: TodoCategory?
    /// 오늘보다 앞선 날짜의 할 일인가(밀린 일 행).
    let isPast: Bool
    var id: UUID { todo.id }
  }

  /// 그릴 행. 방금 끝낸 지난 할 일도 자리를 정리할 때까지 들어 있다.
  let overdue: [Row]
  let remaining: [Row]
  let candidates: [Routine]
  let done: [Row]
  /// 실제로 안 끝낸 지난 할 일 수.
  let overdueCount: Int
  /// 오늘 안 끝낸 할 일 수(후보는 세지 않는다).
  let remainingCount: Int
  let doneCount: Int
  let totalCount: Int

  var message: String {
    Self.message(remaining: remainingCount, total: totalCount, overdue: overdueCount, candidates: candidates.count)
  }

  /// 세 섹션에 그릴 행도 후보도 없다.
  var isEmpty: Bool {
    overdue.isEmpty && remaining.isEmpty && done.isEmpty && candidates.isEmpty
  }

  static func make(snapshot: DaySnapshot, past: [PastTodo], kept: Set<UUID>) -> TodayBriefing {
    let overdue = past
      .filter { !$0.todo.isDone || kept.contains($0.id) }
      .map { Row(todo: $0.todo, category: $0.category, isPast: true) }

    let today = snapshot.groups.flatMap { group in
      group.todos.map { Row(todo: $0, category: group.category, isPast: false) }
    }
    // 안 끝냈고 안 건드린 것 + 방금 끝낸 것은 "남은 일", 끝냈고 안 건드린 것 + 방금 체크를 푼 것은 "끝낸 일".
    let remaining = today.filter { $0.todo.isDone == kept.contains($0.id) }
    let done = today.filter { $0.todo.isDone != kept.contains($0.id) }

    return TodayBriefing(
      overdue: overdue, remaining: remaining, candidates: snapshot.candidates, done: done,
      overdueCount: past.filter { !$0.todo.isDone }.count,
      remainingCount: snapshot.totalCount - snapshot.doneCount,
      doneCount: snapshot.doneCount, totalCount: snapshot.totalCount)
  }

  /// r: 오늘 남은 수, t: 오늘 전체 수, o: 밀린 수, c: 루틴 후보 수.
  static func message(remaining: Int, total: Int, overdue: Int, candidates: Int) -> String {
    if remaining > 0 {
      return overdue > 0 ? "오늘 \(remaining)개 남았고, 밀린 일이 \(overdue)개 있어요." : "오늘 \(remaining)개 남았어요."
    }
    if total > 0 {
      return overdue > 0 ? "오늘 할 일은 다 끝냈어요. 밀린 일이 \(overdue)개 있어요." : "오늘 할 일을 다 끝냈어요."
    }
    if overdue > 0 { return "오늘 잡힌 일은 없고, 밀린 일이 \(overdue)개 있어요." }
    if candidates > 0 { return "오늘 잡힌 일은 없어요. 루틴 후보가 \(candidates)개 있어요." }
    return "오늘 잡힌 일이 없어요. +로 추가해 보세요."
  }
}
