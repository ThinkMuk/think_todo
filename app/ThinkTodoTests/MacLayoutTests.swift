import CoreGraphics
import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct MacLayoutTests {
  @Test func tierBoundaries() {
    #expect(MacLayout.make(width: 1000, hasSelection: false).tier == .compact)
    #expect(MacLayout.make(width: 1439, hasSelection: false).tier == .compact)
    #expect(MacLayout.make(width: 1440, hasSelection: false).tier == .wide)
    #expect(MacLayout.make(width: 1512, hasSelection: false).tier == .wide)
  }

  @Test func fractionalWidthsFollowTheSameBoundary() {
    #expect(MacLayout.make(width: 1439.5, hasSelection: false).tier == .compact)
  }

  @Test func widthBelowTheWindowMinimumStaysCompact() {
    #expect(MacLayout.make(width: 800, hasSelection: false).tier == .compact)
  }

  /// 좁은 창은 곁 칸 하나가 읽을거리·채용을 합쳐 맡고, 상세는 그 자리를 대신한다.
  @Test func compactColumns() {
    #expect(MacLayout.make(width: 1000, hasSelection: false).columns == [.today, .aside])
    #expect(MacLayout.make(width: 1000, hasSelection: true).columns == [.today, .detail])
    #expect(MacLayout.make(width: 1439, hasSelection: true).columns == [.today, .detail])
  }

  /// 넓은 창은 상세가 읽을거리 자리를 대신하고 채용 칸은 그대로 남는다.
  @Test func wideColumns() {
    #expect(MacLayout.make(width: 1440, hasSelection: false).columns == [.today, .reading, .jobs])
    #expect(MacLayout.make(width: 1440, hasSelection: true).columns == [.today, .detail, .jobs])
    #expect(MacLayout.make(width: 1512, hasSelection: true).columns == [.today, .detail, .jobs])
  }

  @Test func todayColumnIsAlwaysFirst() {
    for width: CGFloat in [1000, 1160, 1440, 2560] {
      for hasSelection in [false, true] {
        #expect(MacLayout.make(width: width, hasSelection: hasSelection).columns.first == .today)
      }
    }
  }

  /// 설계 2절 표의 값: 1440에서 484, 1000에서 376.
  @Test func todayWidthMatchesTheDesignTable() {
    #expect(MacLayout.make(width: 1440, hasSelection: false).width(of: .today, windowWidth: 1440) == 484)
    #expect(MacLayout.make(width: 1440, hasSelection: true).width(of: .today, windowWidth: 1440) == 484)
    #expect(MacLayout.make(width: 1000, hasSelection: false).width(of: .today, windowWidth: 1000) == 376)
    #expect(MacLayout.make(width: 1000, hasSelection: true).width(of: .today, windowWidth: 1000) == 376)
    #expect(MacLayout.make(width: 1439, hasSelection: false).width(of: .today, windowWidth: 1439) == 815)
  }

  @Test func fixedColumnWidths() {
    let wide = MacLayout.make(width: 1440, hasSelection: true)
    #expect(wide.width(of: .detail, windowWidth: 1440) == 320)
    #expect(wide.width(of: .jobs, windowWidth: 1440) == 300)
    #expect(MacLayout.make(width: 1440, hasSelection: false).width(of: .reading, windowWidth: 1440) == 320)
    let compact = MacLayout.make(width: 1000, hasSelection: true)
    #expect(compact.width(of: .detail, windowWidth: 1000) == 300)
    #expect(MacLayout.make(width: 1000, hasSelection: false).width(of: .aside, windowWidth: 1000) == 300)
  }

  /// 1000~2000 어느 폭에서도 오늘 칸은 최소 폭 이상이고, 칸 폭 + 칸 사이 + 오른쪽 여백이 사이드바를 뺀 폭과 맞는다.
  @Test func widthsFillTheBoardFrom1000To2000() {
    for step in 0...2000 {
      let width = 1000 + CGFloat(step) / 2
      for hasSelection in [false, true] {
        let layout = MacLayout.make(width: width, hasSelection: hasSelection)
        let widths = layout.widths(windowWidth: width)
        #expect(Set(widths.keys) == Set(layout.columns))
        #expect((widths[.today] ?? 0) >= MacLayout.todayMinWidth)
        let gaps = CGFloat(layout.columns.count - 1) * MacLayout.columnGap
        let total = widths.values.reduce(0, +) + gaps + MacLayout.panelMargin
        #expect(abs(total - (width - MacLayout.sidebarWidth)) < 0.001)
      }
    }
  }

  /// 오늘 칸이 남는 폭을 모두 받는다: 창이 1 넓어지면 오늘 칸도 1 넓어진다(같은 단계 안에서).
  @Test func todayColumnTakesTheRemainingWidth() throws {
    for hasSelection in [false, true] {
      let a = try #require(MacLayout.make(width: 1100, hasSelection: hasSelection).width(of: .today, windowWidth: 1100))
      let b = try #require(MacLayout.make(width: 1101, hasSelection: hasSelection).width(of: .today, windowWidth: 1101))
      #expect(b - a == 1)
      let c = try #require(MacLayout.make(width: 1600, hasSelection: hasSelection).width(of: .today, windowWidth: 1600))
      let d = try #require(MacLayout.make(width: 1601, hasSelection: hasSelection).width(of: .today, windowWidth: 1601))
      #expect(d - c == 1)
    }
  }

  /// 창 최소 폭 밑으로 줄어도 오늘 칸은 최소 폭을 지킨다(넘치는 쪽이 잘린다).
  @Test func todayKeepsItsMinimumBelowTheWindowMinimum() {
    let layout = MacLayout.make(width: 800, hasSelection: false)
    #expect(layout.width(of: .today, windowWidth: 800) == MacLayout.todayMinWidth)
  }

  @Test func constants() {
    #expect(MacLayout.sidebarWidth == 300)
    #expect(MacLayout.readingWidth == 320)
    #expect(MacLayout.jobsWidth == 300)
    #expect(MacLayout.asideWidth == 300)
    #expect(MacLayout.wideDetailWidth == 320)
    #expect(MacLayout.compactDetailWidth == 300)
    #expect(MacLayout.panelMargin == 12)
    #expect(MacLayout.columnGap == 12)
    #expect(MacLayout.todayMinWidth == 360)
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
