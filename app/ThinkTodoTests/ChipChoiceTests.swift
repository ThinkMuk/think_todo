import Foundation
import Testing

@testable import ThinkTodo

@Suite struct ChipChoiceTests {
  private let study = UUID()
  private let home = UUID()

  @Test func startsUncategorized() {
    #expect(ChipChoice().selection == nil)
  }

  @Test func filteringByACategoryMovesTheChipThere() {
    var chip = ChipChoice()
    chip.filterChanged(to: .category(study))
    #expect(chip.selection == study)
  }

  @Test func filteringByUncategorizedClearsTheChip() {
    var chip = ChipChoice()
    chip.userPicked(study)
    chip.filterChanged(to: .uncategorized)
    #expect(chip.selection == nil)
  }

  /// 거르기가 바꾼 칩은 전체로 돌아오면 미분류로 되돌린다.
  @Test func returningToAllResetsAChipTheFilterMoved() {
    var chip = ChipChoice()
    chip.filterChanged(to: .category(study))
    chip.filterChanged(to: .all)
    #expect(chip.selection == nil)
  }

  /// 사용자가 칩에서 직접 고른 값은 전체로 돌아와도 지우지 않는다.
  @Test func returningToAllKeepsAChipTheUserPicked() {
    var chip = ChipChoice()
    chip.userPicked(home)
    chip.filterChanged(to: .all)
    #expect(chip.selection == home)
  }

  /// 거른 뒤에 칩을 직접 바꿨다면 그 값이 이긴다.
  @Test func aPickAfterFilteringWinsOverTheReset() {
    var chip = ChipChoice()
    chip.filterChanged(to: .category(study))
    chip.userPicked(home)
    chip.filterChanged(to: .all)
    #expect(chip.selection == home)
  }

  /// 같은 카테고리를 거른 칩을 사용자가 다시 같은 값으로 골라도 직접 고른 것이다.
  @Test func repickingTheFilteredCategoryCountsAsAUserPick() {
    var chip = ChipChoice()
    chip.filterChanged(to: .category(study))
    chip.userPicked(study)
    chip.filterChanged(to: .all)
    #expect(chip.selection == study)
  }

  /// 사용자가 이미 고른 카테고리로 거르면 거르기가 값을 바꾼 것이 아니므로 전체로 돌아와도 남는다.
  @Test func filteringByTheCategoryTheUserAlreadyPickedChangesNothing() {
    var chip = ChipChoice()
    chip.userPicked(study)
    chip.filterChanged(to: .category(study))
    chip.filterChanged(to: .all)
    #expect(chip.selection == study)
  }

  /// 미분류 칩에서 미분류로 거르는 것도 값을 바꾸지 않는다. 직접 고른 값이 이어 남아 있지도 않다.
  @Test func filteringByUncategorizedOnAnUncategorizedChipLeavesItUncategorized() {
    var chip = ChipChoice()
    chip.filterChanged(to: .uncategorized)
    chip.filterChanged(to: .all)
    #expect(chip.selection == nil)
  }

  /// 다른 카테고리로 거르면 지금처럼 그 카테고리로 따라간다. 직접 고른 값도 덮어쓴다.
  @Test func switchingToAnotherCategoryFollowsTheFilter() {
    var chip = ChipChoice()
    chip.filterChanged(to: .category(study))
    chip.filterChanged(to: .category(home))
    #expect(chip.selection == home)

    chip.userPicked(study)
    chip.filterChanged(to: .category(home))
    #expect(chip.selection == home)
  }

  @Test func filterOverwritingAUserPickCanBeResetByAll() {
    var chip = ChipChoice()
    chip.userPicked(home)
    chip.filterChanged(to: .category(study))
    #expect(chip.selection == study)
    chip.filterChanged(to: .all)
    #expect(chip.selection == nil)
  }

  /// 처음 그릴 때 이미 전체이면 아무것도 하지 않는다.
  @Test func allOnAFreshChipChangesNothing() {
    var chip = ChipChoice()
    chip.filterChanged(to: .all)
    #expect(chip.selection == nil)
  }
}
