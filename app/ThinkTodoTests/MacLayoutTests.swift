import CoreGraphics
import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct MacLayoutTests {
  /// 설계 4.2 표의 "새" 값(좁은 창): 창 폭, 오늘, 곁 칸.
  private static let compactTable: [(window: CGFloat, today: CGFloat, aside: CGFloat)] = [
    (1000, 376, 300), (1100, 476, 300), (1114, 490, 300), (1200, 543, 333), (1280, 593, 363), (1360, 642, 394),
    (1439, 691, 424),
  ]

  /// 설계 4.2 표의 "새" 값(넓은 창): 창 폭, 오늘, 읽을거리, 채용.
  private static let wideTable: [(window: CGFloat, today: CGFloat, reading: CGFloat, jobs: CGFloat)] = [
    (1440, 484, 320, 300), (1512, 556, 320, 300), (1600, 644, 320, 300), (1728, 772, 320, 300), (1886, 930, 320, 300),
    (1920, 950, 327, 307), (2200, 1118, 385, 361), (2560, 1334, 459, 431),
  ]

  /// 맥북 기본 해상도 폭에서 4.1 식으로 계산한 값: 창 폭, 오늘, 오른쪽 칸들의 합(좁은 창은 곁 칸, 넓은 창은 읽을거리 + 채용),
  /// 오늘이 차지하는 비율(%, 반올림).
  private static let macBookTable: [(window: CGFloat, today: CGFloat, side: CGFloat, todayPercent: CGFloat)] = [
    (1280, 593, 363, 62), (1352, 637, 391, 62), (1440, 484, 620, 44), (1470, 514, 620, 45), (1512, 556, 620, 47),
    (1728, 772, 620, 55), (1800, 844, 620, 58),
  ]

  /// 오늘 칸을 뺀 칸 폭의 합.
  private func sideWidth(_ widths: [MacLayout.Column: CGFloat]) -> CGFloat {
    widths.filter { $0.key != .today }.values.reduce(0, +)
  }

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

  /// 설계 4.2 표의 "새" 값: 오늘, 곁 칸(좁은 창), 읽을거리와 채용(넓은 창). 상세는 대신하는 칸의 폭을 쓴다.
  @Test func widthsMatchTheDesignTable() {
    for row in Self.compactTable {
      let list = MacLayout.make(width: row.window, hasSelection: false).widths(windowWidth: row.window)
      #expect(list[.today] == row.today, "오늘 W=\(row.window)")
      #expect(list[.aside] == row.aside, "곁 칸 W=\(row.window)")
      let detail = MacLayout.make(width: row.window, hasSelection: true).widths(windowWidth: row.window)
      #expect(detail[.today] == row.today, "상세가 열린 오늘 W=\(row.window)")
      #expect(detail[.detail] == row.aside, "상세 W=\(row.window)")
    }
    for row in Self.wideTable {
      let list = MacLayout.make(width: row.window, hasSelection: false).widths(windowWidth: row.window)
      #expect(list[.today] == row.today, "오늘 W=\(row.window)")
      #expect(list[.reading] == row.reading, "읽을거리 W=\(row.window)")
      #expect(list[.jobs] == row.jobs, "채용 W=\(row.window)")
      let detail = MacLayout.make(width: row.window, hasSelection: true).widths(windowWidth: row.window)
      #expect(detail[.today] == row.today, "상세가 열린 오늘 W=\(row.window)")
      #expect(detail[.detail] == row.reading, "상세 W=\(row.window)")
      #expect(detail[.jobs] == row.jobs, "상세가 열린 채용 W=\(row.window)")
    }
  }

  /// 하한 폭에서는 읽을거리 320, 채용 300, 곁 칸 300이다(설계 4.1: 지금 폭이 하한).
  @Test func columnWidthsAtTheMinimum() {
    let wide = MacLayout.make(width: 1440, hasSelection: true)
    #expect(wide.width(of: .detail, windowWidth: 1440) == 320)
    #expect(wide.width(of: .jobs, windowWidth: 1440) == 300)
    #expect(MacLayout.make(width: 1440, hasSelection: false).width(of: .reading, windowWidth: 1440) == 320)
    let compact = MacLayout.make(width: 1000, hasSelection: true)
    #expect(compact.width(of: .detail, windowWidth: 1000) == 300)
    #expect(MacLayout.make(width: 1000, hasSelection: false).width(of: .aside, windowWidth: 1000) == 300)
  }

  /// 1000~2560 어느 폭에서도 칸 폭의 합 + 칸 사이가 사이드바와 오른쪽 여백을 뺀 폭(W − 312)과 맞는다(고른 할 일이 있어도).
  @Test func widthsFillTheBoardFrom1000To2560() {
    for step in 0...3120 {
      let width = 1000 + CGFloat(step) / 2
      for hasSelection in [false, true] {
        let layout = MacLayout.make(width: width, hasSelection: hasSelection)
        let widths = layout.widths(windowWidth: width)
        #expect(Set(widths.keys) == Set(layout.columns))
        let gaps = CGFloat(layout.columns.count - 1) * MacLayout.columnGap
        let total = widths.values.reduce(0, +) + gaps
        #expect(abs(total - (width - MacLayout.sidebarWidth - MacLayout.panelMargin)) < 0.001)
      }
    }
  }

  /// 어느 폭에서도 곁 칸 ≥ 300, 읽을거리 ≥ 320, 채용 ≥ 300, 오늘 ≥ 360이고, 상세는 대신하는 칸의 폭과 같다.
  @Test func columnsKeepTheirMinimumWidthAtEveryWidth() throws {
    for step in 0...3120 {
      let width = 1000 + CGFloat(step) / 2
      let list = MacLayout.make(width: width, hasSelection: false)
      let widths = list.widths(windowWidth: width)
      let detail = MacLayout.make(width: width, hasSelection: true).widths(windowWidth: width)
      #expect((widths[.today] ?? 0) >= MacLayout.todayMinWidth, "오늘 W=\(width)")
      if list.tier == .compact {
        let aside = try #require(widths[.aside])
        #expect(aside >= MacLayout.asideMinWidth, "곁 칸 W=\(width)")
        #expect(detail[.detail] == aside, "상세 W=\(width)")
      } else {
        let reading = try #require(widths[.reading])
        #expect(reading >= MacLayout.readingWidth, "읽을거리 W=\(width)")
        #expect((widths[.jobs] ?? 0) >= MacLayout.jobsWidth, "채용 W=\(width)")
        #expect(detail[.detail] == reading, "상세 W=\(width)")
        #expect(detail[.jobs] == widths[.jobs], "상세가 열린 채용 W=\(width)")
      }
      #expect(detail[.today] == widths[.today], "상세가 열린 오늘 W=\(width)")
    }
  }

  /// 맥북 기본 폭(1280~1800): 오늘 : (곁 칸 또는 읽을거리 + 채용)이 4.1 식의 값이다. 좁은 창은 62:38, 넓은 창은 1886까지 하한이 비율을 이긴다.
  @Test func macBookDefaultWidthsMatchTheFormula() {
    for row in Self.macBookTable {
      for hasSelection in [false, true] {
        let widths = MacLayout.make(width: row.window, hasSelection: hasSelection).widths(windowWidth: row.window)
        let today = widths[.today] ?? 0
        let side = sideWidth(widths)
        #expect(today == row.today, "오늘 W=\(row.window) 선택=\(hasSelection)")
        #expect(side == row.side, "오른쪽 칸 합 W=\(row.window) 선택=\(hasSelection)")
        #expect((today / (today + side) * 100).rounded() == row.todayPercent, "비율 W=\(row.window)")
      }
    }
  }

  /// 좁은 창 1115~1439 모든 폭에서 오늘 : 곁 칸이 62:38이다(±1 퍼센트포인트). 1114 이하는 곁 칸 하한(300)이 비율을 이긴다.
  @Test func narrowWindowsKeepA62To38Ratio() {
    for step in 0...648 {
      let width = 1115 + CGFloat(step) / 2
      for hasSelection in [false, true] {
        let widths = MacLayout.make(width: width, hasSelection: hasSelection).widths(windowWidth: width)
        let today = widths[.today] ?? 0
        let aside = widths[.aside] ?? widths[.detail] ?? 0
        let todayShare = today / (today + aside) * 100
        #expect(abs(todayShare - 62) <= 1, "오늘 비율 W=\(width): \(todayShare)")
        #expect(abs(100 - todayShare - 38) <= 1, "곁 칸 비율 W=\(width)")
      }
    }
  }

  /// 곁 칸 폭은 `asideShare`에서, 넓은 창의 오른쪽 두 칸은 `sideShare`에서 나온다(반올림 0.5 이내). 상수 하나로 비율이 바뀐다.
  @Test func sharesComeFromTheConstants() {
    for width in stride(from: CGFloat(1115), through: 1439, by: 1) {
      let room = width - MacLayout.sidebarWidth - MacLayout.panelMargin - MacLayout.columnGap
      let aside = MacLayout.make(width: width, hasSelection: false).width(of: .aside, windowWidth: width) ?? 0
      #expect(abs(aside - MacLayout.asideShare * room) <= 0.5, "곁 칸 W=\(width)")
    }
    for width in stride(from: CGFloat(1887), through: 2560, by: 1) {
      let room = width - MacLayout.sidebarWidth - MacLayout.panelMargin - MacLayout.columnGap * 2
      let widths = MacLayout.make(width: width, hasSelection: false).widths(windowWidth: width)
      let side = (widths[.reading] ?? 0) + (widths[.jobs] ?? 0)
      #expect(abs(side - MacLayout.sideShare * room) <= 0.5, "읽을거리 + 채용 W=\(width)")
    }
  }

  /// 하한 폭 근처에서는 오늘 칸이 남는 폭을 모두 받는다: 창이 1 넓어지면 오늘 칸도 1 넓어진다.
  /// 1100은 곁 칸, 1600은 읽을거리 + 채용이 하한에 걸려 있는 폭이다(그 위에서는 비율대로 나눠 가진다).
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
    #expect(MacLayout.asideMinWidth == 300)
    #expect(MacLayout.sideMinWidth == 620)
    #expect(MacLayout.asideShare == 0.38)
    #expect(MacLayout.sideShare == 0.40)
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
