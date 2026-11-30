import Foundation

/// 루틴 후보 판정(설계 6.1). "이미 결정했는가"는 결정적 id(계약 3장)의 레코드가 있는지로만 본다.
public enum RoutineRules {
  /// `date` 화면에 후보로 보일 루틴. `sortOrder`, `createdAt`, `id` 순으로 정렬해 돌려준다.
  /// - `todos`, `skips`는 삭제 표시된 것까지 전부 넘긴다. 삭제돼도, 미루기로 `date`가 달라져도 결정한 것으로 본다.
  public static func candidates(
    on date: CalendarDate, routines: [Routine], todos: [Todo], skips: [RoutineSkip]
  ) -> [Routine] {
    let decidedTodoIDs = Set(todos.map(\.id))
    let decidedSkipIDs = Set(skips.map(\.id))
    return routines
      .filter { routine in
        routine.deletedAt == nil
          && routine.isActive
          && routine.startDate <= date
          && routine.weekdays.contains(date.isoWeekday)
          && !decidedTodoIDs.contains(DeterministicID.routineTodo(routineId: routine.id, date: date))
          && !decidedSkipIDs.contains(DeterministicID.routineSkip(routineId: routine.id, date: date))
      }
      // sortOrder가 같을 수 있어(기기마다 따로 만든다) createdAt, id로 끝까지 가려 기기마다 같은 순서가 나오게 한다.
      .sorted { ($0.sortOrder, $0.createdAt, $0.id.uuidString) < ($1.sortOrder, $1.createdAt, $1.id.uuidString) }
  }
}
