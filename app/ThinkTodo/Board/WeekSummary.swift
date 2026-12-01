import Foundation
import ThinkTodoCore

/// 한 주의 요약. 주간 띠의 눈금(거르기 적용)과 사이드바의 카테고리별 개수(거르기 무관)를 한 번에 계산한다.
struct WeekSummary: Equatable {
  struct Day: Equatable, Identifiable {
    let date: CalendarDate
    let total: Int
    let done: Int

    var id: CalendarDate { date }
  }

  struct CategoryCount: Equatable, Identifiable {
    /// 이 줄을 누르면 걸리는 거르기.
    let filter: CategoryFilter
    let name: String
    /// 미분류는 색이 없다.
    let colorHex: String?
    /// 그 주의 할 일 수. 끝낸 것도 센다.
    let count: Int

    var id: CategoryFilter { filter }
  }

  /// 거르기를 적용한 날짜별 수. 읽어 온 하루마다 하나다.
  let days: [Day]
  /// 거르기와 무관한 카테고리별 수. 넘겨받은 순서대로 전부(0개도), 미분류는 1개 이상일 때만 맨 끝에.
  let categories: [CategoryCount]
  /// 거르기와 무관한 그 주 전체 할 일 수.
  let totalCount: Int

  /// 카테고리는 `snapshot`의 묶음이 가진 것으로 센다(`CategoryFilter`와 같은 이유). 목록에 없는 카테고리의 묶음은 개수에서 빠지고
  /// `totalCount`에만 든다.
  static func make(snapshots: [DaySnapshot], categories: [TodoCategory], filter: CategoryFilter) -> WeekSummary {
    let days = snapshots.map { snapshot in
      let counts = filter.counts(in: snapshot)
      return Day(date: snapshot.date, total: counts.total, done: counts.done)
    }

    let groups = snapshots.flatMap(\.groups)
    var countsByCategory: [UUID: Int] = [:]
    var uncategorized = 0
    for group in groups {
      if let id = group.category?.id {
        countsByCategory[id, default: 0] += group.todos.count
      } else {
        uncategorized += group.todos.count
      }
    }

    var counts = categories.map { category in
      CategoryCount(
        filter: .category(category.id), name: category.name, colorHex: category.color,
        count: countsByCategory[category.id] ?? 0)
    }
    if uncategorized > 0 {
      counts.append(CategoryCount(filter: .uncategorized, name: "미분류", colorHex: nil, count: uncategorized))
    }

    return WeekSummary(days: days, categories: counts, totalCount: groups.reduce(0) { $0 + $1.todos.count })
  }
}
