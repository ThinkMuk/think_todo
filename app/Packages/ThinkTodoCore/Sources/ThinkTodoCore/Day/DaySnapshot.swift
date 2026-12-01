import Foundation

/// 하루 화면에 그릴 내용. 저장소가 읽어 온 레코드를 넘기면 순수 계산으로 만든다.
public struct DaySnapshot: Equatable, Sendable {
  public struct Group: Equatable, Sendable {
    public let category: Category?
    public let todos: [Todo]
  }

  public let date: CalendarDate
  /// 카테고리 `sortOrder` 순, 미분류(`category == nil`)는 맨 뒤. 할 일이 없는 카테고리는 그룹을 만들지 않는다.
  public let groups: [Group]
  /// 결정하지 않은 루틴 후보. 할 일이 아니므로 아래 개수에 들어가지 않는다.
  public let candidates: [Routine]

  /// 후보를 제외한 완료 개수.
  public var doneCount: Int { groups.reduce(0) { $0 + $1.todos.filter(\.isDone).count } }
  /// 후보를 제외한 할 일 개수.
  public var totalCount: Int { groups.reduce(0) { $0 + $1.todos.count } }

  /// `todos`, `skips`는 삭제 표시된 것까지 전부 넘긴다(후보 판정이 삭제 표시된 레코드의 존재를 본다).
  /// `categories`는 삭제된 것이 섞여 있어도 되고, 삭제된 카테고리는 없는 것으로 다룬다.
  public static func make(
    date: CalendarDate, categories: [Category], todos: [Todo],
    routines: [Routine], skips: [RoutineSkip]
  ) -> DaySnapshot {
    let groups = grouped(
      todos.filter { $0.deletedAt == nil && $0.date == date }, by: liveCategories(categories))

    return DaySnapshot(
      date: date, groups: groups,
      candidates: RoutineRules.candidates(on: date, routines: routines, todos: todos, skips: skips))
  }

  /// 삭제되지 않은 카테고리를 `sortOrder`, `createdAt`, `id` 순으로. 지난 날짜 조회(`PastTodos`)와 같은 규칙을 쓴다.
  static func liveCategories(_ categories: [Category]) -> [Category] {
    categories
      .filter { $0.deletedAt == nil }
      .sorted { ($0.sortOrder, $0.createdAt, $0.id.uuidString) < ($1.sortOrder, $1.createdAt, $1.id.uuidString) }
  }

  /// 할 일을 카테고리별로 묶는다. `liveCategories`의 순서, 미분류는 맨 뒤, 할 일이 없는 카테고리는 만들지 않는다.
  /// 삭제된 카테고리와, 아직 안 올라와 모르는 카테고리(서버는 외래 키를 걸지 않는다)의 할 일은 미분류로 둔다.
  /// 삭제 표시와 날짜는 거르지 않는다. 부르는 쪽이 이미 걸러서 넘긴다.
  static func grouped(_ todos: [Todo], by liveCategories: [Category]) -> [Group] {
    let liveCategoryIDs = Set(liveCategories.map(\.id))
    let todosByCategory = Dictionary(
      grouping: todos,
      by: { todo in todo.categoryId.flatMap { liveCategoryIDs.contains($0) ? $0 : nil } })

    var groups = liveCategories.compactMap { category -> Group? in
      guard let members = todosByCategory[category.id] else { return nil }
      return Group(category: category, todos: sorted(members))
    }
    if let uncategorized = todosByCategory[nil] {
      groups.append(Group(category: nil, todos: sorted(uncategorized)))
    }
    return groups
  }

  private static func sorted(_ todos: [Todo]) -> [Todo] {
    // sortOrder가 같을 수 있어(기기마다 따로 만든다) createdAt, id로 끝까지 가려 기기마다 같은 순서가 나오게 한다.
    todos.sorted { ($0.sortOrder, $0.createdAt, $0.id.uuidString) < ($1.sortOrder, $1.createdAt, $1.id.uuidString) }
  }
}
