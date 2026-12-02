import Foundation
import Testing

@testable import ThinkTodo

/// 위젯 치수(`WidgetMetrics`)와 거기서 나오는 줄 수(`WidgetLayout`, `TodoListSlots`).
/// 설계 문서 3.1·3.2절의 계산을 그대로 옮긴 값이다. 줄 수는 상수에서 계산한다(2·3·4를 박아 두지 않는다).
@Suite struct WidgetLayoutTests {
  // MARK: - 치수

  @Test func largeFixedShareIsTheSumOfItsParts() {
    // 22+6+11+4+13+14+6+6 = 82. 이 값이 맞아야 안쪽 높이 322에서 2·3·4줄이 나온다.
    #expect(WidgetMetrics.Large.dividerBlockHeight == 13)
    #expect(WidgetMetrics.Large.listVerticalInset == 6)
    #expect(WidgetMetrics.Large.fixedHeight == 82)
  }

  @Test func largeWeekRowIsTheSumOfItsParts() {
    // 위 0.5 + 링 20 + 사이 2 + 숫자 줄 9 + 아래 0.5
    #expect(WidgetMetrics.Large.weekRowHeight == 32)
  }

  @Test func mediumFitsTheDesignsInnerHeightExactly() {
    // 22+8+6+72+18 = 126: 158 높이에서 안쪽 여백 16씩을 뺀 값.
    let medium = WidgetMetrics.Medium.self
    let fit = medium.headerHeight + medium.headerGap + medium.listVerticalInset
      + CGFloat(medium.rows) * medium.rowHeight + medium.moreRowHeight
    #expect(fit == 126)
    #expect(158 - 2 * WidgetMetrics.margin == 126)
  }

  @Test func largeInnerHeightOfTheDesignSize() {
    #expect(354 - 2 * WidgetMetrics.margin == 322)
    #expect(338 - 2 * WidgetMetrics.margin == 306)
  }

  // MARK: - 대형의 줄 수

  @Test func linesAtTheDesignHeightAreTwoThreeFourBySixFiveFourWeeks() {
    #expect(WidgetLayout.largeListLines(availableHeight: 322, weekCount: 6) == 2)
    #expect(WidgetLayout.largeListLines(availableHeight: 322, weekCount: 5) == 3)
    #expect(WidgetLayout.largeListLines(availableHeight: 322, weekCount: 4) == 4)
  }

  @Test func otherHeightsGiveOtherLines() {
    // 줄 수는 높이에서 나온다. 더 큰 위젯은 줄이 늘고 더 작은 위젯은 준다.
    #expect(WidgetLayout.largeListLines(availableHeight: 346, weekCount: 6) == 3)
    #expect(WidgetLayout.largeListLines(availableHeight: 346, weekCount: 5) == 4)
    #expect(WidgetLayout.largeListLines(availableHeight: 346, weekCount: 4) == 5)
    #expect(WidgetLayout.largeListLines(availableHeight: 298, weekCount: 6) == 1)
    #expect(WidgetLayout.largeListLines(availableHeight: 298, weekCount: 5) == 2)
    #expect(WidgetLayout.largeListLines(availableHeight: 298, weekCount: 4) == 3)
  }

  @Test func aLineAppearsExactlyWhenARowFits() {
    // 6주: 322 - 82 - 192 = 48 이 두 줄. 1pt 모자라면 한 줄로 줄고, 24pt 늘면 한 줄이 는다.
    #expect(WidgetLayout.largeListLines(availableHeight: 321, weekCount: 6) == 1)
    #expect(WidgetLayout.largeListLines(availableHeight: 322, weekCount: 6) == 2)
    #expect(WidgetLayout.largeListLines(availableHeight: 345, weekCount: 6) == 2)
    #expect(WidgetLayout.largeListLines(availableHeight: 346, weekCount: 6) == 3)
  }

  @Test func linesNeverGoBelowZero() {
    #expect(WidgetLayout.largeListLines(availableHeight: 100, weekCount: 6) == 0)
    #expect(WidgetLayout.largeListLines(availableHeight: 0, weekCount: 4) == 0)
    #expect(WidgetLayout.largeListLines(availableHeight: -10, weekCount: 5) == 0)
    // 목록 면 안쪽 여백 6과 첫 줄이 다 들어가지 않으면 0.
    #expect(WidgetLayout.largeListLines(availableHeight: 82 + 128 + 23, weekCount: 4) == 0)
  }

  @Test func subPointRoundingNoiseDoesNotCostALine() {
    // 화면이 알려 주는 높이가 321.999…처럼 나와도 두 줄이다.
    #expect(WidgetLayout.largeListLines(availableHeight: 321.995, weekCount: 6) == 2)
    #expect(WidgetLayout.largeListLines(availableHeight: 322.004, weekCount: 6) == 2)
    #expect(WidgetLayout.largeListLines(availableHeight: 321.9, weekCount: 6) == 1, "0.1pt 모자란 것은 노이즈가 아니다")
  }

  // MARK: - 넘칠 때 "+n개 더"

  /// 안 끝낸 할 일 `todo`개 다음에 끝낸 할 일 `done`개(앱이 목록을 보내는 순서).
  private func rows(todo: Int, done: Int = 0) -> [Bool] {
    Array(repeating: false, count: todo) + Array(repeating: true, count: done)
  }

  @Test func largeShowsEverythingWhenItFits() {
    let none = TodoListSlots(isDone: [], lines: 3, more: .replacesLastLine)
    #expect(none.visibleCount == 0)
    #expect(none.moreCount == 0)

    let exact = TodoListSlots(isDone: rows(todo: 3), lines: 3, more: .replacesLastLine)
    #expect(exact.visibleCount == 3)
    #expect(exact.moreCount == 0, "줄 수와 같으면 넘치지 않는다")
  }

  @Test func largeOverflowTurnsTheLastLineIntoTheMoreRow() {
    // 설계 3.1: 넘치는 날 실제로 보이는 할 일은 6주 1개, 5주 2개, 4주 3개.
    let sixWeeks = TodoListSlots(isDone: rows(todo: 5), lines: 2, more: .replacesLastLine)
    #expect(sixWeeks.visibleCount == 1)
    #expect(sixWeeks.moreCount == 4)

    let fiveWeeks = TodoListSlots(isDone: rows(todo: 6), lines: 3, more: .replacesLastLine)
    #expect(fiveWeeks.visibleCount == 2)
    #expect(fiveWeeks.moreCount == 4)

    let fourWeeks = TodoListSlots(isDone: rows(todo: 4), lines: 4, more: .replacesLastLine)
    #expect(fourWeeks.visibleCount == 4, "네 개가 네 줄에 들어가면 넘치지 않는다")
    #expect(fourWeeks.moreCount == 0)
    let fourWeeksOver = TodoListSlots(isDone: rows(todo: 5), lines: 4, more: .replacesLastLine)
    #expect(fourWeeksOver.visibleCount == 3)
    #expect(fourWeeksOver.moreCount == 2)
  }

  @Test func largeCountsOnlyTheUnfinishedAmongTheHiddenRows() {
    // 설계 3.1: "+n개 더"는 숨은 줄 가운데 안 끝낸 것만 센다(`TodayLayout.hiddenRemainingCount`와 같다).
    // 안 끝낸 4 + 끝낸 3, 세 줄: 세 줄 뒤에 안 끝낸 것이 남으니 두 줄만 보이고, 숨은 다섯 줄 가운데 안 끝낸 2개만 센다.
    let slots = TodoListSlots(isDone: rows(todo: 4, done: 3), lines: 3, more: .replacesLastLine)
    #expect(slots.visibleCount == 2)
    #expect(slots.moreCount == 2)
  }

  @Test func largeWithOnlyFinishedRowsHiddenShowsEveryLineAndNoMoreRow() {
    // 옛 `hiddenRemainingCount`는 숨은 줄에 안 끝낸 것이 없으면 0이었고 "외 n개"를 그리지 않았다.
    // 넘쳐도 숨는 것이 끝낸 것뿐이면 줄을 다 보이고 "+n개 더" 줄을 두지 않는다.
    let slots = TodoListSlots(isDone: rows(todo: 2, done: 3), lines: 3, more: .replacesLastLine)
    #expect(slots.visibleCount == 3)
    #expect(slots.moreCount == 0)

    let allDone = TodoListSlots(isDone: rows(todo: 0, done: 6), lines: 2, more: .replacesLastLine)
    #expect(allDone.visibleCount == 2)
    #expect(allDone.moreCount == 0)
  }

  @Test func largeCountsTheActualHiddenRowsNotAnAssumedOrder() {
    // 끝낸 줄이 가운데 끼어 있어도 숨은 조각에서 센다. 세 줄 뒤에 안 끝낸 것이 있어 두 줄만 보이고,
    // 숨은 [안 끝낸, 끝낸, 안 끝낸] 가운데 안 끝낸 2개를 센다.
    let mixed = TodoListSlots(isDone: [false, true, false, true, false], lines: 3, more: .replacesLastLine)
    #expect(mixed.visibleCount == 2)
    #expect(mixed.moreCount == 2)

    // 세 줄 뒤가 [끝낸]뿐이면 넘쳐도 줄을 다 보인다.
    let tailDone = TodoListSlots(isDone: [false, true, false, true], lines: 3, more: .replacesLastLine)
    #expect(tailDone.visibleCount == 3)
    #expect(tailDone.moreCount == 0)

    // 두 줄이면: 세 줄째가 안 끝낸 것이라 한 줄만 보이고, 숨은 [끝낸, 안 끝낸] 가운데 안 끝낸 1개.
    let two = TodoListSlots(isDone: [false, true, false], lines: 2, more: .replacesLastLine)
    #expect(two.visibleCount == 1)
    #expect(two.moreCount == 1)
  }

  @Test func largeWithOneLineShowsOnlyTheMoreRowWhenItOverflows() {
    let fits = TodoListSlots(isDone: rows(todo: 1), lines: 1, more: .replacesLastLine)
    #expect(fits.visibleCount == 1)
    #expect(fits.moreCount == 0)

    let over = TodoListSlots(isDone: rows(todo: 3), lines: 1, more: .replacesLastLine)
    #expect(over.visibleCount == 0)
    #expect(over.moreCount == 3)

    let overButDone = TodoListSlots(isDone: rows(todo: 1, done: 2), lines: 1, more: .replacesLastLine)
    #expect(overButDone.visibleCount == 1, "숨는 것이 끝낸 것뿐이면 한 줄을 그대로 보인다")
    #expect(overButDone.moreCount == 0)
  }

  @Test func noLinesShowNothingAndNoMoreRow() {
    // 줄이 하나도 없으면 "+n개 더"를 그릴 자리도 없다.
    for more in [TodoListSlots.More.replacesLastLine, .extraLine] {
      let zero = TodoListSlots(isDone: rows(todo: 4), lines: 0, more: more)
      #expect(zero.visibleCount == 0)
      #expect(zero.moreCount == 0)
      let negative = TodoListSlots(isDone: rows(todo: 4), lines: -2, more: more)
      #expect(negative.visibleCount == 0)
      #expect(negative.moreCount == 0)
    }
  }

  @Test func mediumKeepsAllThreeLinesAndAddsTheMoreRowBelow() {
    let lines = WidgetMetrics.Medium.rows
    let fits = TodoListSlots(isDone: rows(todo: 3), lines: lines, more: .extraLine)
    #expect(fits.visibleCount == 3)
    #expect(fits.moreCount == 0)

    let few = TodoListSlots(isDone: rows(todo: 2), lines: lines, more: .extraLine)
    #expect(few.visibleCount == 2)
    #expect(few.moreCount == 0)

    let over = TodoListSlots(isDone: rows(todo: 8), lines: lines, more: .extraLine)
    #expect(over.visibleCount == 3, "중형은 세 줄을 다 그리고 그 아래에 줄을 더한다")
    #expect(over.moreCount == 5)

    let justOver = TodoListSlots(isDone: rows(todo: 4), lines: lines, more: .extraLine)
    #expect(justOver.visibleCount == 3)
    #expect(justOver.moreCount == 1)
  }

  @Test func mediumCountsOnlyTheUnfinishedAmongTheHiddenRows() {
    let lines = WidgetMetrics.Medium.rows
    // 안 끝낸 4 + 끝낸 4: 세 줄은 모두 안 끝낸 것, 숨은 다섯 줄 가운데 안 끝낸 1개.
    let some = TodoListSlots(isDone: rows(todo: 4, done: 4), lines: lines, more: .extraLine)
    #expect(some.visibleCount == 3)
    #expect(some.moreCount == 1)

    // 숨는 것이 끝낸 것뿐이면 "+n개 더" 줄을 두지 않는다.
    let onlyDoneHidden = TodoListSlots(isDone: rows(todo: 2, done: 5), lines: lines, more: .extraLine)
    #expect(onlyDoneHidden.visibleCount == 3)
    #expect(onlyDoneHidden.moreCount == 0)

    let allDone = TodoListSlots(isDone: rows(todo: 0, done: 8), lines: lines, more: .extraLine)
    #expect(allDone.visibleCount == 3)
    #expect(allDone.moreCount == 0)
  }

  @Test func moreRowTextIsPlusNAndMore() {
    #expect(TodoListSlots.moreText(4) == "+4개 더")
    #expect(TodoListSlots.moreText(1) == "+1개 더")
  }
}
