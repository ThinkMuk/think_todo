import Foundation
import ThinkTodoCore

/// 사이드바에서 고른 카테고리 거르기. 목록과 주간 띠의 눈금이 같은 규칙으로 센다.
enum CategoryFilter: Hashable, Sendable {
  case all
  case category(UUID)
  case uncategorized

  /// 묶음 중 거르기에 맞는 것만. 판정은 `todo.categoryId`가 아니라 묶음의 카테고리로 한다:
  /// 코어가 삭제됐거나 모르는 카테고리의 할 일을 미분류 묶음에 두므로, 화면에 보이는 묶음과 같은 답이 나온다.
  func apply(to groups: [DaySnapshot.Group]) -> [DaySnapshot.Group] {
    switch self {
    case .all: groups
    case .category(let id): groups.filter { $0.category?.id == id }
    case .uncategorized: groups.filter { $0.category == nil }
    }
  }

  /// 루틴 후보 중 거르기에 맞는 것만. 루틴은 카테고리가 지워져도 `categoryId`를 비우지 않으므로,
  /// 할 일 묶음과 같은 답이 나오게 살아 있는 카테고리 기준으로 판정한다(지워졌거나 모르는 카테고리는 미분류).
  func apply(to routines: [Routine], categories: [TodoCategory]) -> [Routine] {
    guard self != .all else { return routines }
    let live = Set(categories.filter { $0.deletedAt == nil }.map(\.id))
    return routines.filter { routine in
      let id = routine.categoryId.flatMap { live.contains($0) ? $0 : nil }
      switch self {
      case .all: return true
      case .category(let wanted): return id == wanted
      case .uncategorized: return id == nil
      }
    }
  }

  /// 거른 뒤의 끝낸 수와 전체 수(칸 머리의 `완료 / 전체`).
  func counts(in snapshot: DaySnapshot) -> (done: Int, total: Int) {
    let todos = apply(to: snapshot.groups).flatMap(\.todos)
    return (todos.filter(\.isDone).count, todos.count)
  }
}
