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

  // MARK: 루틴 후보

  /// 집 1개, 공부 1개, 미분류 1개.
  private func makeRoutines() -> [Routine] {
    [
      BoardFixtures.routine("청소 루틴", on: day, categoryId: home.id),
      BoardFixtures.routine("복습", on: day, categoryId: study.id),
      BoardFixtures.routine("회고", on: day, categoryId: nil),
    ]
  }

  @Test func allKeepsEveryRoutine() {
    let routines = makeRoutines()
    #expect(CategoryFilter.all.apply(to: routines, categories: [home, study]) == routines)
  }

  @Test func categoryKeepsOnlyRoutinesOfThatCategory() {
    let kept = CategoryFilter.category(study.id).apply(to: makeRoutines(), categories: [home, study])
    #expect(kept.map(\.title) == ["복습"])
  }

  @Test func uncategorizedKeepsOnlyRoutinesWithoutCategory() {
    let kept = CategoryFilter.uncategorized.apply(to: makeRoutines(), categories: [home, study])
    #expect(kept.map(\.title) == ["회고"])
  }

  @Test func unknownCategoryKeepsNoRoutine() {
    #expect(CategoryFilter.category(UUID()).apply(to: makeRoutines(), categories: [home, study]).isEmpty)
  }

  /// 루틴은 카테고리가 지워져도 `categoryId`를 비우지 않는다. 할 일처럼 미분류로 본다.
  @Test func routinesOfADeletedCategoryCountAsUncategorized() {
    var gone = BoardFixtures.category("지움", sortOrder: 2)
    gone.deletedAt = BoardFixtures.stamp
    let orphan = BoardFixtures.routine("고아", on: day, categoryId: gone.id)
    let routines = makeRoutines() + [orphan]
    let categories = [home, study, gone]

    #expect(CategoryFilter.uncategorized.apply(to: routines, categories: categories).map(\.title) == ["회고", "고아"])
    #expect(CategoryFilter.category(gone.id).apply(to: routines, categories: categories).isEmpty)
  }

  /// 아직 안 올라와 모르는 카테고리(서버는 외래 키를 걸지 않는다)도 미분류다.
  @Test func routinesOfAnUnknownCategoryCountAsUncategorized() {
    let orphan = BoardFixtures.routine("모름", on: day, categoryId: UUID())
    let kept = CategoryFilter.uncategorized.apply(to: [orphan], categories: [home, study])
    #expect(kept.map(\.title) == ["모름"])
  }

  @Test func filteringNoRoutinesGivesNothing() {
    #expect(CategoryFilter.category(home.id).apply(to: [], categories: [home]).isEmpty)
    #expect(CategoryFilter.uncategorized.apply(to: [], categories: [home]).isEmpty)
  }

  @Test func filtersAreHashableForUseAsSelection() {
    let id = UUID()
    let set: Set<CategoryFilter> = [.all, .uncategorized, .category(id), .category(id)]
    #expect(set.count == 3)
  }
}

extension CategoryFilterTests {
  private var empty: TodoCategory { BoardFixtures.category("운동", sortOrder: 2) }

  @Test func sectionsListEveryCategoryEvenWhenEmpty() {
    let gym = empty
    let snapshot = makeSnapshot(categories: [home, study, gym])
    let sections = CategoryFilter.all.sections(of: snapshot.groups, categories: [home, study, gym])
    #expect(sections.map(\.category?.id) == [home.id, study.id, gym.id, nil])
    #expect(sections.map(\.todos.count) == [2, 1, 0, 2])
  }

  @Test func sectionsHideUncategorizedWhenItHasNoTodos() {
    let snapshot = BoardFixtures.snapshot(on: day, categories: [home], todos: [])
    let sections = CategoryFilter.all.sections(of: snapshot.groups, categories: [home])
    #expect(sections == [CategoryFilter.Section(category: home, todos: [])])
  }

  @Test func sectionsForOneCategoryKeepItEvenWhenEmpty() {
    let gym = empty
    let snapshot = makeSnapshot(categories: [home, study, gym])
    let sections = CategoryFilter.category(gym.id).sections(of: snapshot.groups, categories: [home, study, gym])
    #expect(sections == [CategoryFilter.Section(category: gym, todos: [])])
  }

  @Test func sectionsForUncategorizedShowOnlyThatGroup() {
    let snapshot = makeSnapshot()
    let sections = CategoryFilter.uncategorized.sections(of: snapshot.groups, categories: [home, study])
    #expect(sections.map(\.category?.id) == [nil])
    #expect(sections.first?.todos.count == 2)
  }
}
