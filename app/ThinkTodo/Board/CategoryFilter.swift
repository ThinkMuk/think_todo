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

  /// 목록에 그릴 섹션 하나. 할 일이 없는 카테고리도 섹션이 될 수 있다(`DaySnapshot.Group`은 빈 묶음을 만들지 않는다).
  struct Section: Equatable, Sendable {
    let category: TodoCategory?
    let todos: [Todo]
  }

  /// 맥 오늘 칸의 섹션: 할 일이 없는 카테고리도 머리글(과 +)을 보이려고 살아 있는 카테고리를 전부 나열한다.
  /// `categories`는 살아 있는 카테고리를 보일 순서대로 넘긴다. 미분류는 할 일이 있을 때만, 맨 뒤에 둔다.
  /// 카테고리로 거르면 그 카테고리 하나만(비어 있어도) 남는다.
  func sections(of groups: [DaySnapshot.Group], categories: [TodoCategory]) -> [Section] {
    let kept = apply(to: groups)
    let wanted: [TodoCategory] =
      switch self {
      case .all: categories
      case .category(let id): categories.filter { $0.id == id }
      case .uncategorized: []
      }
    var sections = wanted.map { category in
      Section(category: category, todos: kept.first { $0.category?.id == category.id }?.todos ?? [])
    }
    // 목록에 없는 카테고리의 묶음(읽는 사이 목록이 바뀐 경우)과 미분류는 뒤에 그대로 붙인다.
    let listed = Set(wanted.map(\.id))
    for group in kept where group.category.map({ !listed.contains($0.id) }) ?? true {
      sections.append(Section(category: group.category, todos: group.todos))
    }
    return sections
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
