import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct WeekSummaryTests {
  private let week = WeekRange.containing(CalendarDate(year: 2026, month: 12, day: 1))  // 11/29(일) ~ 12/5(토)
  private let home = BoardFixtures.category("집", sortOrder: 0, color: "#F2C94C")
  private let study = BoardFixtures.category("공부", sortOrder: 1, color: "#56CCF2")
  private let exercise = BoardFixtures.category("운동", sortOrder: 2, color: "#6FCF97")

  private var categories: [TodoCategory] { [home, study, exercise] }

  /// 11/29: 집 1(끝냄) + 미분류 1 / 12/1: 집 2(1개 끝냄) + 공부 1 / 12/5: 미분류 1(끝냄). 나머지 날은 비었다.
  private func makeSnapshots(withUncategorized: Bool = true) -> [DaySnapshot] {
    let nov29 = week[0]
    let dec1 = week[2]
    let dec5 = week[6]
    var todos = [
      BoardFixtures.todo("빨래", on: nov29, categoryId: home.id, isDone: true),
      BoardFixtures.todo("청소", on: dec1, categoryId: home.id, isDone: true),
      BoardFixtures.todo("설거지", on: dec1, categoryId: home.id),
      BoardFixtures.todo("독서", on: dec1, categoryId: study.id),
    ]
    if withUncategorized {
      todos += [
        BoardFixtures.todo("전화", on: nov29, categoryId: nil),
        BoardFixtures.todo("산책", on: dec5, categoryId: nil, isDone: true),
      ]
    }
    return week.map { date in
      BoardFixtures.snapshot(on: date, categories: categories, todos: todos.filter { $0.date == date })
    }
  }

  @Test func daysApplyTheFilter() {
    let all = WeekSummary.make(snapshots: makeSnapshots(), categories: categories, filter: .all)
    #expect(all.days.map(\.date) == week)
    #expect(all.days.map(\.total) == [2, 0, 3, 0, 0, 0, 1])
    #expect(all.days.map(\.done) == [1, 0, 1, 0, 0, 0, 1])

    let onlyHome = WeekSummary.make(snapshots: makeSnapshots(), categories: categories, filter: .category(home.id))
    #expect(onlyHome.days.map(\.total) == [1, 0, 2, 0, 0, 0, 0])
    #expect(onlyHome.days.map(\.done) == [1, 0, 1, 0, 0, 0, 0])

    let none = WeekSummary.make(snapshots: makeSnapshots(), categories: categories, filter: .uncategorized)
    #expect(none.days.map(\.total) == [1, 0, 0, 0, 0, 0, 1])
    #expect(none.days.map(\.done) == [0, 0, 0, 0, 0, 0, 1])
  }

  @Test func dayIdentityIsItsDate() {
    let summary = WeekSummary.make(snapshots: makeSnapshots(), categories: categories, filter: .all)
    #expect(summary.days.map(\.id) == week)
  }

  @Test func categoryCountsIncludeDoneAndFollowTheGivenOrder() {
    let summary = WeekSummary.make(snapshots: makeSnapshots(), categories: categories, filter: .all)
    #expect(summary.categories.map(\.name) == ["집", "공부", "운동", "미분류"])
    #expect(summary.categories.map(\.count) == [3, 1, 0, 2])
  }

  @Test func categoryCountsCarryFilterAndColor() {
    let summary = WeekSummary.make(snapshots: makeSnapshots(), categories: categories, filter: .all)
    #expect(summary.categories.map(\.filter) == [.category(home.id), .category(study.id), .category(exercise.id), .uncategorized])
    #expect(summary.categories.map(\.colorHex) == ["#F2C94C", "#56CCF2", "#6FCF97", nil])
    #expect(summary.categories.map(\.id) == summary.categories.map(\.filter))
  }

  @Test func categoryCountsIgnoreTheFilter() {
    let all = WeekSummary.make(snapshots: makeSnapshots(), categories: categories, filter: .all)
    for filter in [CategoryFilter.category(home.id), .category(study.id), .uncategorized, .category(UUID())] {
      let filtered = WeekSummary.make(snapshots: makeSnapshots(), categories: categories, filter: filter)
      #expect(filtered.categories == all.categories)
      #expect(filtered.totalCount == all.totalCount)
    }
  }

  @Test func totalCountIsTheWholeWeek() {
    let summary = WeekSummary.make(snapshots: makeSnapshots(), categories: categories, filter: .category(study.id))
    #expect(summary.totalCount == 6)
  }

  @Test func uncategorizedEntryAppearsOnlyWhenThereIsOne() {
    let summary = WeekSummary.make(
      snapshots: makeSnapshots(withUncategorized: false), categories: categories, filter: .all)
    #expect(summary.categories.map(\.name) == ["집", "공부", "운동"])
    #expect(summary.totalCount == 4)
  }

  @Test func categoriesWithoutTodosStillListed() {
    let summary = WeekSummary.make(
      snapshots: week.map { BoardFixtures.snapshot(on: $0, categories: categories, todos: []) },
      categories: categories, filter: .all)
    #expect(summary.categories.map(\.count) == [0, 0, 0])
    #expect(summary.totalCount == 0)
    #expect(summary.days.allSatisfy { $0.total == 0 && $0.done == 0 })
  }

  @Test func nothingReadYetGivesAnEmptySummary() {
    let summary = WeekSummary.make(snapshots: [], categories: categories, filter: .all)
    #expect(summary.days.isEmpty)
    #expect(summary.categories.map(\.count) == [0, 0, 0])
    #expect(summary.totalCount == 0)
  }

  /// 삭제된 카테고리의 할 일은 코어가 미분류 묶음에 두므로 주간 개수에서도 미분류다.
  @Test func todosOfADeletedCategoryCountAsUncategorized() {
    var gone = BoardFixtures.category("지움", sortOrder: 3)
    gone.deletedAt = BoardFixtures.stamp
    let orphan = BoardFixtures.todo("고아", on: week[1], categoryId: gone.id)
    let snapshots = week.map { date in
      BoardFixtures.snapshot(on: date, categories: categories + [gone], todos: [orphan].filter { $0.date == date })
    }

    let summary = WeekSummary.make(snapshots: snapshots, categories: categories, filter: .all)
    #expect(summary.categories.map(\.name) == ["집", "공부", "운동", "미분류"])
    #expect(summary.categories.map(\.count) == [0, 0, 0, 1])
  }
}
