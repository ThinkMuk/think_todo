import CoreGraphics
import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct MacLayoutTests {
  @Test func tierBoundaries() {
    #expect(MacLayout.make(width: 1000, hasSelection: false).tier == .narrow)
    #expect(MacLayout.make(width: 1159, hasSelection: false).tier == .narrow)
    #expect(MacLayout.make(width: 1160, hasSelection: false).tier == .regular)
    #expect(MacLayout.make(width: 1439, hasSelection: false).tier == .regular)
    #expect(MacLayout.make(width: 1440, hasSelection: false).tier == .wide)
    #expect(MacLayout.make(width: 1512, hasSelection: false).tier == .wide)
  }

  @Test func fractionalWidthsFollowTheSameBoundaries() {
    #expect(MacLayout.make(width: 1159.5, hasSelection: false).tier == .narrow)
    #expect(MacLayout.make(width: 1439.5, hasSelection: false).tier == .regular)
  }

  @Test func widthBelowTheWindowMinimumStaysNarrow() {
    #expect(MacLayout.make(width: 800, hasSelection: false).tier == .narrow)
  }

  @Test func narrowColumns() {
    #expect(MacLayout.make(width: 1000, hasSelection: false).columns == [.picked, .next])
    #expect(MacLayout.make(width: 1000, hasSelection: true).columns == [.picked, .detail])
    #expect(MacLayout.make(width: 1159, hasSelection: true).columns == [.picked, .detail])
  }

  @Test func regularColumns() {
    #expect(MacLayout.make(width: 1160, hasSelection: false).columns == [.previous, .picked, .next])
    #expect(MacLayout.make(width: 1160, hasSelection: true).columns == [.previous, .picked, .detail])
    #expect(MacLayout.make(width: 1439, hasSelection: true).columns == [.previous, .picked, .detail])
  }

  @Test func wideColumns() {
    #expect(MacLayout.make(width: 1440, hasSelection: false).columns == [.previous, .picked, .next, .aside])
    #expect(MacLayout.make(width: 1440, hasSelection: true).columns == [.previous, .picked, .next, .detail])
    #expect(MacLayout.make(width: 1512, hasSelection: true).columns == [.previous, .picked, .next, .detail])
  }

  /// 넓은 창은 밀린 일·루틴 후보를 곁 칸이 맡고, 나머지는 고른 날 칸 안에 둔다.
  @Test func overdueAndCandidatesStayInPickedUnlessWide() {
    for width: CGFloat in [1000, 1159, 1160, 1439] {
      let layout = MacLayout.make(width: width, hasSelection: false)
      #expect(layout.showsOverdueInPicked)
      #expect(layout.showsCandidatesInPicked)
    }
    for width: CGFloat in [1440, 1512, 2560] {
      let layout = MacLayout.make(width: width, hasSelection: false)
      #expect(!layout.showsOverdueInPicked)
      #expect(!layout.showsCandidatesInPicked)
    }
  }

  @Test func pickedColumnIsAlwaysThere() {
    for width: CGFloat in [1000, 1160, 1440, 2560] {
      for hasSelection in [false, true] {
        #expect(MacLayout.make(width: width, hasSelection: hasSelection).columns.contains(.picked))
      }
    }
  }

  @Test func constants() {
    #expect(MacLayout.sidebarWidth == 280)
    #expect(MacLayout.asideWidth == 300)
    #expect(MacLayout.detailWidth == 280)
    #expect(MacLayout.sideDayMinWidth == 200)
    #expect(MacLayout.pickedMinWidth == 360)
    #expect(MacLayout.minWindowWidth == 1000)
    #expect(MacLayout.minWindowHeight == 600)
  }

  @Test func layoutsAreEquatable() {
    #expect(MacLayout.make(width: 1200, hasSelection: true) == MacLayout.make(width: 1300, hasSelection: true))
    #expect(MacLayout.make(width: 1200, hasSelection: true) != MacLayout.make(width: 1200, hasSelection: false))
  }
}

@Suite struct MacSelectionTests {
  private let day = CalendarDate(year: 2026, month: 12, day: 1)

  @Test func sameIdAndOriginAreEqual() {
    let id = UUID()
    #expect(MacSelection(id: id, origin: .day(day)) == MacSelection(id: id, origin: .day(day)))
  }

  @Test func originDistinguishesTheSameTodo() {
    let id = UUID()
    let selections: Set<MacSelection> = [
      MacSelection(id: id, origin: .day(day)),
      MacSelection(id: id, origin: .day(day.adding(days: 1))),
      MacSelection(id: id, origin: .overdue),
    ]
    #expect(selections.count == 3)
  }
}
