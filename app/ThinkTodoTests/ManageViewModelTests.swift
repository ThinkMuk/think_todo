import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// `onLocalChange`가 몇 번 불렸는지 센다.
@MainActor
private final class ChangeCounter {
  var count = 0
}

@MainActor
@Suite struct ManageViewModelTests {
  private let day = CalendarDate(year: 2026, month: 12, day: 1)

  /// 테스트 중의 `AppEnvironment`는 메모리 저장소로 조립된다.
  private func makeModel(counter: ChangeCounter? = nil) throws -> (model: ManageViewModel, service: TodoService) {
    let service = try AppEnvironment(mode: .test).service
    let model = ManageViewModel(service: service, onLocalChange: { counter?.count += 1 })
    return (model, service)
  }

  @Test func newRoutineDefaultsToEverydayStartingToday() throws {
    let (model, _) = try makeModel()

    let draft = model.newRoutineDraft(today: day)

    #expect(draft.weekdays == [1, 2, 3, 4, 5, 6, 7])
    #expect(draft.startDate == day)
    #expect(draft.isActive)
    #expect(draft.title.isEmpty)
    #expect(draft.categoryId == nil)
  }

  @Test func emptyWeekdaysCannotBeSaved() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    var draft = model.newRoutineDraft(today: day)
    draft.title = "운동"
    draft.weekdays = []

    #expect(await model.save(routine: draft) == false)

    #expect(model.errorMessage != nil)  // 코어가 거절한 오류를 화면에 보인다
    #expect(model.routines.isEmpty)
    #expect(try await service.routines().isEmpty)  // 저장소에도 없다
    #expect(counter.count == 0)  // 실패한 쓰기는 변경 신호를 보내지 않는다
  }

  @Test func deletingCategoryMovesTodosToUncategorized() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    var draft = model.newCategoryDraft()
    draft.name = "집"
    #expect(await model.save(category: draft))
    _ = try await service.addTodo(title: "빨래", date: day, categoryId: draft.id)
    #expect(try await service.day(day).groups.map { $0.category?.name } == ["집"])

    await model.delete(category: draft.id)

    #expect(model.categories.isEmpty)
    let groups = try await service.day(day).groups
    #expect(groups.map { $0.category?.id } == [nil])  // 미분류 하나뿐이다
    #expect(groups.first?.todos.map(\.title) == ["빨래"])
    #expect(counter.count == 2)  // 저장 1번, 삭제 1번
  }

  @Test func newCategoryDraftAppendsAfterExistingOnes() async throws {
    let (model, _) = try makeModel()
    #expect(model.newCategoryDraft().sortOrder == 0)

    var first = model.newCategoryDraft()
    first.name = "집"
    #expect(await model.save(category: first))
    var second = model.newCategoryDraft()
    second.name = "공부"
    #expect(second.sortOrder == 1)
    #expect(await model.save(category: second))

    #expect(model.categories.map(\.name) == ["집", "공부"])
  }

  @Test func everyPaletteColorIsAcceptedByTheCore() async throws {
    let (model, _) = try makeModel()
    #expect(!DesignTokens.categoryPalette.isEmpty)
    for (index, choice) in DesignTokens.categoryPalette.enumerated() {
      var draft = model.newCategoryDraft()
      draft.name = "색 \(index)"
      draft.color = choice.hex
      #expect(await model.save(category: draft), "\(choice.hex)")
    }
    #expect(model.errorMessage == nil)
    #expect(model.categories.count == DesignTokens.categoryPalette.count)
  }

  @Test func coreRejectionOfBlankCategoryNameIsShownNotStored() async throws {
    let counter = ChangeCounter()
    let (model, _) = try makeModel(counter: counter)
    var draft = model.newCategoryDraft()
    draft.name = "   "

    #expect(await model.save(category: draft) == false)

    #expect(model.errorMessage != nil)
    #expect(model.categories.isEmpty)
    #expect(counter.count == 0)
    model.dismissError()
    #expect(model.errorMessage == nil)
  }

  @Test func savedRoutineKeepsEditsAndBlankMemoBecomesNil() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    var draft = model.newRoutineDraft(today: day)
    draft.title = "  운동  "
    draft.memo = "   "
    draft.weekdays = [1, 3, 5]

    #expect(await model.save(routine: draft))

    let saved = try #require(model.routines.first)
    #expect(saved.title == "운동")
    #expect(saved.memo == nil)
    #expect(saved.weekdays == [1, 3, 5])
    #expect(counter.count == 1)
    // 월·수·금만 후보가 된다(2026-12-01은 화요일).
    #expect(try await service.day(day).candidates.isEmpty)
    #expect(try await service.day(day.adding(days: 1)).candidates.map(\.title) == ["운동"])
  }

  @Test func turningRoutineOffKeepsItListedButNotACandidate() async throws {
    let (model, service) = try makeModel()
    var draft = model.newRoutineDraft(today: day)
    draft.title = "운동"
    #expect(await model.save(routine: draft))
    #expect(try await service.day(day).candidates.count == 1)

    var edited = try #require(model.routines.first)
    edited.isActive = false
    #expect(await model.save(routine: edited))

    #expect(model.routines.map(\.isActive) == [false])
    #expect(try await service.day(day).candidates.isEmpty)
  }

  @Test func deletingRoutineRemovesItFromTheList() async throws {
    let counter = ChangeCounter()
    let (model, _) = try makeModel(counter: counter)
    var draft = model.newRoutineDraft(today: day)
    draft.title = "운동"
    #expect(await model.save(routine: draft))

    await model.delete(routine: draft.id)

    #expect(model.routines.isEmpty)
    #expect(counter.count == 2)
  }
}
