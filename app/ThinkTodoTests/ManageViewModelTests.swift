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

  // MARK: - 편집 시트의 저장 (`editing:`)

  @Test func editingCategoryKeepsFieldsAnotherDeviceChangedMeanwhile() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    var draft = model.newCategoryDraft()
    draft.name = "집"
    #expect(await model.save(category: draft))
    let opened = try #require(model.categories.first)

    // 시트를 연 뒤 다른 기기가 색을 바꿨다(동기화로 들어왔다고 보고 코어로 직접 저장한다).
    var otherDevice = opened
    otherDevice.color = DesignTokens.categoryPalette[5].hex
    try await service.save(category: otherDevice)

    var edited = opened
    edited.name = "회사"
    #expect(await model.save(category: edited, editing: opened))

    let saved = try #require(model.categories.first)
    #expect(saved.name == "회사")
    #expect(saved.color == otherDevice.color, "손대지 않은 색은 열 때의 값으로 되돌리지 않는다")
    #expect(counter.count == 2)  // 새로 만들기 1번, 수정 1번
  }

  @Test func editingCategoryWithNothingChangedClosesWithoutWritingOrSignaling() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    var draft = model.newCategoryDraft()
    draft.name = "집"
    #expect(await model.save(category: draft))
    let opened = try #require(model.categories.first)

    // 그 사이 다른 기기가 색을 바꿨어도 아무것도 안 고친 저장은 그 값을 건드리지 않는다.
    var otherDevice = opened
    otherDevice.color = DesignTokens.categoryPalette[5].hex
    try await service.save(category: otherDevice)
    let stored = try #require(try await service.categories().first)

    #expect(await model.save(category: opened, editing: opened))  // true라서 시트가 닫힌다

    #expect(try await service.categories() == [stored], "updatedAt까지 그대로다")
    #expect(model.categories == [stored], "목록은 저장소와 맞춰 다시 읽는다")
    #expect(counter.count == 1)  // 새로 만들 때의 1번뿐이다
    #expect(model.errorMessage == nil)
  }

  @Test func editingRoutineKeepsFieldsAnotherDeviceChangedMeanwhile() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    var draft = model.newRoutineDraft(today: day)
    draft.title = "운동"
    draft.memo = "30분"
    #expect(await model.save(routine: draft))
    let opened = try #require(model.routines.first)

    // 시트를 연 뒤 다른 기기가 요일과 켜기/끄기를 바꿨다.
    var otherDevice = opened
    otherDevice.weekdays = [2, 4]
    otherDevice.isActive = false
    try await service.save(routine: otherDevice)

    var edited = opened
    edited.title = "달리기"
    #expect(await model.save(routine: edited, editing: opened))

    let saved = try #require(model.routines.first)
    #expect(saved.title == "달리기")
    #expect(saved.memo == "30분")
    #expect(saved.weekdays == [2, 4], "손대지 않은 요일은 열 때의 값으로 되돌리지 않는다")
    #expect(!saved.isActive)
    #expect(counter.count == 2)
  }

  @Test func editingRoutineTreatsNilAndEmptyMemoAsTheSame() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    var draft = model.newRoutineDraft(today: day)
    draft.title = "운동"
    #expect(await model.save(routine: draft))
    let opened = try #require(model.routines.first)
    #expect(opened.memo == nil)
    let stored = try #require(try await service.routines().first)

    // 시트는 메모 칸을 빈 문자열로 열고 그대로 합쳐 넘긴다: nil -> "" (공백뿐인 것도 같다).
    for blank in ["", "   "] {
      var edited = opened
      edited.memo = blank
      #expect(await model.save(routine: edited, editing: opened))
    }
    // 열 때 저장된 메모가 빈 문자열이었던 경우도 nil과 같다.
    var legacy = opened
    legacy.memo = ""
    #expect(await model.save(routine: opened, editing: legacy))

    #expect(try await service.routines() == [stored], "updatedAt까지 그대로다")
    #expect(counter.count == 1)  // 새로 만들 때의 1번뿐이다
    #expect(model.errorMessage == nil)
  }

  @Test func editingRoutineStoresClearedMemoAsNilAndNewMemoAsGiven() async throws {
    let counter = ChangeCounter()
    let (model, _) = try makeModel(counter: counter)
    var draft = model.newRoutineDraft(today: day)
    draft.title = "운동"
    draft.memo = "30분"
    #expect(await model.save(routine: draft))
    let withMemo = try #require(model.routines.first)

    var cleared = withMemo
    cleared.memo = ""
    #expect(await model.save(routine: cleared, editing: withMemo))
    let withoutMemo = try #require(model.routines.first)
    #expect(withoutMemo.memo == nil)

    var written = withoutMemo
    written.memo = "  새 메모 "
    #expect(await model.save(routine: written, editing: withoutMemo))
    #expect(model.routines.first?.memo == "  새 메모 ")
    #expect(counter.count == 3)
  }

  @Test func editingARecordDeletedMeanwhileDoesNotBringItBack() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    var categoryDraft = model.newCategoryDraft()
    categoryDraft.name = "집"
    #expect(await model.save(category: categoryDraft))
    var routineDraft = model.newRoutineDraft(today: day)
    routineDraft.title = "운동"
    #expect(await model.save(routine: routineDraft))
    let openedCategory = try #require(model.categories.first)
    let openedRoutine = try #require(model.routines.first)

    // 시트를 연 뒤 다른 기기가 지웠다.
    try await service.delete(category: openedCategory.id)
    try await service.delete(routine: openedRoutine.id)

    var editedCategory = openedCategory
    editedCategory.name = "회사"
    var editedRoutine = openedRoutine
    editedRoutine.title = "달리기"
    #expect(await model.save(category: editedCategory, editing: openedCategory) == false)
    #expect(model.errorMessage != nil)
    model.dismissError()
    #expect(await model.save(routine: editedRoutine, editing: openedRoutine) == false)
    #expect(model.errorMessage != nil)

    #expect(model.categories.isEmpty)
    #expect(model.routines.isEmpty)
    #expect(try await service.categories().isEmpty)
    #expect(try await service.routines().isEmpty)
    #expect(counter.count == 2)  // 새로 만든 2번뿐이다
  }

  @Test func editingWithAnInvalidChangeShowsTheErrorAndKeepsTheStoredRecord() async throws {
    let counter = ChangeCounter()
    let (model, service) = try makeModel(counter: counter)
    var categoryDraft = model.newCategoryDraft()
    categoryDraft.name = "집"
    #expect(await model.save(category: categoryDraft))
    var routineDraft = model.newRoutineDraft(today: day)
    routineDraft.title = "운동"
    #expect(await model.save(routine: routineDraft))
    let openedCategory = try #require(model.categories.first)
    let openedRoutine = try #require(model.routines.first)

    var blankName = openedCategory
    blankName.name = "   "
    #expect(await model.save(category: blankName, editing: openedCategory) == false)
    #expect(model.errorMessage != nil)
    model.dismissError()
    var noWeekdays = openedRoutine
    noWeekdays.weekdays = []
    #expect(await model.save(routine: noWeekdays, editing: openedRoutine) == false)
    #expect(model.errorMessage != nil)

    #expect(try await service.categories() == [openedCategory])
    #expect(try await service.routines() == [openedRoutine])
    #expect(counter.count == 2)  // 새로 만든 2번뿐이다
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
