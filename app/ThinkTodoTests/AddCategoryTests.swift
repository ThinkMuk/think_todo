import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 아래 입력창의 칩 목록과 섹션 머리글 +의 이름 계산을 고정한다.
@Suite struct AddCategoryTests {
  private let stamp = Date(timeIntervalSince1970: 1_790_000_000)

  private func category(_ name: String, color: String = "#43654B", sortOrder: Int = 0) -> TodoCategory {
    TodoCategory(id: UUID(), name: name, color: color, sortOrder: sortOrder, createdAt: stamp, updatedAt: stamp)
  }

  @Test func optionsStartWithUncategorizedThenFollowCategoryOrder() {
    let study = category("공부", color: "#56CCF2", sortOrder: 0)
    let workout = category("운동", sortOrder: 1)
    let options = AddCategory.options(from: [study, workout])

    #expect(options.map(\.name) == ["미분류", "공부", "운동"])
    #expect(options.map(\.id) == [nil, study.id, workout.id])
    #expect(options.map(\.colorHex) == [nil, "#56CCF2", "#43654B"])
  }

  @Test func noCategoriesLeavesOnlyUncategorized() {
    #expect(AddCategory.options(from: []) == [AddCategory.Option(id: nil, name: "미분류", colorHex: nil)])
  }

  /// 맥 칩 메뉴: 항목은 `options`와 같은 순서이고, 고른 항목 하나에만 체크가 붙는다.
  @Test func menuItemsFollowOptionsAndCheckOnlyTheChosenOne() {
    let study = category("공부", sortOrder: 0)
    let workout = category("운동", sortOrder: 1)
    let categories = [study, workout]
    let items = AddCategory.menuItems(from: categories, selection: workout.id)

    #expect(items.map(\.option) == AddCategory.options(from: categories))
    #expect(items.map(\.isChecked) == [false, false, true])
    #expect(AddCategory.menuItems(from: categories, selection: study.id).map(\.isChecked) == [false, true, false])
  }

  /// 아무것도 고르지 않았거나 지워진 카테고리를 고른 채면 미분류에 체크가 붙는다(칩이 "미분류"로 보이는 것과 같다).
  @Test func menuItemsCheckUncategorizedWhenNothingOrAnUnknownCategoryIsChosen() {
    let study = category("공부")
    #expect(AddCategory.menuItems(from: [study], selection: nil).map(\.isChecked) == [true, false])
    #expect(AddCategory.menuItems(from: [study], selection: UUID()).map(\.isChecked) == [true, false])
    #expect(AddCategory.menuItems(from: [], selection: UUID()).map(\.isChecked) == [true])
  }

  @Test func resolvedKeepsKnownCategoryAndFallsBackToUncategorized() {
    let study = category("공부")
    #expect(AddCategory.resolved(nil, in: [study]) == nil)
    #expect(AddCategory.resolved(study.id, in: [study]) == study.id)
    // 다른 곳에서 지워진 카테고리를 고른 채로 두었으면 미분류로 넣는다.
    #expect(AddCategory.resolved(UUID(), in: [study]) == nil)
    #expect(AddCategory.resolved(study.id, in: []) == nil)
  }

  @Test func optionForShowsChosenOrUncategorized() {
    let study = category("공부", color: "#56CCF2")
    #expect(AddCategory.option(for: study.id, in: [study]).name == "공부")
    #expect(AddCategory.option(for: study.id, in: [study]).colorHex == "#56CCF2")
    #expect(AddCategory.option(for: nil, in: [study]).name == "미분류")
    #expect(AddCategory.option(for: UUID(), in: [study]).id == nil)
  }

  @Test func sectionAddLabelNamesTheCategory() {
    #expect(AddCategory.sectionAddLabel(categoryName: "운동") == "운동에 할 일 추가")
    #expect(AddCategory.sectionAddLabel(categoryName: nil) == "미분류에 할 일 추가")
  }
}
