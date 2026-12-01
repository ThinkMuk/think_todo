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
