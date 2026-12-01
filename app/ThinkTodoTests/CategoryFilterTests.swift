import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct CategoryFilterTests {
  private let day = CalendarDate(year: 2026, month: 12, day: 1)
  private let home = BoardFixtures.category("집", sortOrder: 0)
  private let study = BoardFixtures.category("공부", sortOrder: 1)

  /// 집 2개(1개 끝냄), 공부 1개, 미분류 2개(1개 끝냄).
  private func makeSnapshot(categories: [TodoCategory]? = nil, extra: [Todo] = []) -> DaySnapshot {
    let todos =
      [
        BoardFixtures.todo("빨래", on: day, categoryId: home.id, isDone: true),
        BoardFixtures.todo("청소", on: day, categoryId: home.id),
        BoardFixtures.todo("독서", on: day, categoryId: study.id),
        BoardFixtures.todo("산책", on: day, categoryId: nil, isDone: true),
        BoardFixtures.todo("전화", on: day, categoryId: nil),
      ] + extra
    return BoardFixtures.snapshot(on: day, categories: categories ?? [home, study], todos: todos)
  }

  @Test func allKeepsEveryGroup() {
    let snapshot = makeSnapshot()
    #expect(CategoryFilter.all.apply(to: snapshot.groups) == snapshot.groups)
    #expect(snapshot.groups.count == 3)
  }

  @Test func categoryKeepsOnlyThatGroup() {
    let snapshot = makeSnapshot()
    let groups = CategoryFilter.category(study.id).apply(to: snapshot.groups)
    #expect(groups.compactMap(\.category?.id) == [study.id])
    #expect(groups.flatMap(\.todos).map(\.title) == ["독서"])
  }

  @Test func uncategorizedKeepsOnlyTheGroupWithoutCategory() {
    let snapshot = makeSnapshot()
    let groups = CategoryFilter.uncategorized.apply(to: snapshot.groups)
    #expect(groups.count == 1)
    #expect(groups.first?.category == nil)
    #expect(Set(groups.flatMap(\.todos).map(\.title)) == ["산책", "전화"])
  }

  @Test func unknownCategoryKeepsNothing() {
    let snapshot = makeSnapshot()
    #expect(CategoryFilter.category(UUID()).apply(to: snapshot.groups).isEmpty)
  }

  @Test func applyToNothingGivesNothing() {
    #expect(CategoryFilter.all.apply(to: []).isEmpty)
    #expect(CategoryFilter.uncategorized.apply(to: []).isEmpty)
  }

  @Test func countsAreTakenAfterFiltering() {
    let snapshot = makeSnapshot()
    #expect(CategoryFilter.all.counts(in: snapshot) == (done: 2, total: 5))
    #expect(CategoryFilter.category(home.id).counts(in: snapshot) == (done: 1, total: 2))
    #expect(CategoryFilter.category(study.id).counts(in: snapshot) == (done: 0, total: 1))
    #expect(CategoryFilter.uncategorized.counts(in: snapshot) == (done: 1, total: 2))
    #expect(CategoryFilter.category(UUID()).counts(in: snapshot) == (done: 0, total: 0))
  }

  @Test func countsOfAnEmptyDayAreZero() {
    let snapshot = BoardFixtures.snapshot(on: day, categories: [home], todos: [])
    #expect(CategoryFilter.all.counts(in: snapshot) == (done: 0, total: 0))
    #expect(CategoryFilter.category(home.id).counts(in: snapshot) == (done: 0, total: 0))
  }

  /// 삭제된 카테고리의 할 일은 코어가 미분류 묶음에 둔다. 거르기도 묶음의 카테고리로 판정해 같은 답을 낸다.
  @Test func todosOfADeletedCategoryCountAsUncategorized() {
    var gone = BoardFixtures.category("지움", sortOrder: 2)
    gone.deletedAt = BoardFixtures.stamp
    let orphan = BoardFixtures.todo("고아", on: day, categoryId: gone.id)
    let snapshot = makeSnapshot(categories: [home, study, gone], extra: [orphan])

    #expect(CategoryFilter.uncategorized.counts(in: snapshot) == (done: 1, total: 3))
    #expect(CategoryFilter.category(gone.id).counts(in: snapshot) == (done: 0, total: 0))
  }

  @Test func filtersAreHashableForUseAsSelection() {
    let id = UUID()
    let set: Set<CategoryFilter> = [.all, .uncategorized, .category(id), .category(id)]
    #expect(set.count == 3)
  }
}
