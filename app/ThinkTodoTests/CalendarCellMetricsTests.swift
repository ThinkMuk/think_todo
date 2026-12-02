import CoreGraphics
import Testing

@testable import ThinkTodo

@Suite struct CalendarCellMetricsTests {
  typealias Variant = CalendarDayCell.Variant

  struct Case: Sendable, CustomTestStringConvertible {
    let size: CGSize
    let variant: Variant

    var testDescription: String { "\(variant.rawValue) \(size.width)x\(size.height)" }
  }

  /// 7열 칸 폭(폰 화면 폭 ÷ 7, 넓은 창)과 높이 시안, 아주 좁은 칸.
  static let cases: [Case] = {
    let sizes = [
      CGSize(width: 46, height: 54), CGSize(width: 45.714285, height: 54),
      CGSize(width: 80, height: 54), CGSize(width: 128.57, height: 54),
      CGSize(width: 46, height: 44), CGSize(width: 30, height: 44), CGSize(width: 30, height: 54),
    ]
    return sizes.flatMap { size in Variant.allCases.map { Case(size: size, variant: $0) } }
  }()

  /// 링을 그릴 수 없거나 배지가 안 들어갈 만큼 작은 칸.
  static let tinyCases: [Case] = {
    let sizes = [
      CGSize.zero, CGSize(width: 10, height: 10), CGSize(width: 8, height: 54),
      CGSize(width: 46, height: 10), CGSize(width: 46, height: 22), CGSize(width: 15, height: 44),
    ]
    return sizes.flatMap { size in Variant.allCases.map { Case(size: size, variant: $0) } }
  }()

  /// 배지 폭 후보: 한 자리와 두 자리 이상.
  private static let badgeWidths: [CGFloat] = [16, 22]

  private func metrics(_ testCase: Case) -> CalendarCellMetrics {
    CalendarCellMetrics(cellSize: testCase.size, variant: testCase.variant)
  }

  private func cellRect(_ testCase: Case) -> CGRect {
    CGRect(origin: .zero, size: testCase.size)
  }

  /// 좌표를 직접 비교한다(`CGRect.contains`는 크기 0인 사각형에서 헷갈린다).
  private func isInside(_ rect: CGRect, of size: CGSize) -> Bool {
    let slack = 1e-9
    return rect.width >= 0 && rect.height >= 0
      && rect.minX >= -slack && rect.minY >= -slack
      && rect.maxX <= size.width + slack && rect.maxY <= size.height + slack
  }

  // MARK: 보통 칸

  @Test(arguments: CalendarCellMetricsTests.cases)
  func ringIsCenteredHorizontally(_ testCase: Case) {
    let ring = metrics(testCase).ringRect
    #expect(abs(ring.midX - testCase.size.width / 2) < 1e-9)
  }

  @Test(arguments: CalendarCellMetricsTests.cases)
  func ringIsSquareAndInsideTheCell(_ testCase: Case) {
    let ring = metrics(testCase).ringRect
    #expect(ring.width == ring.height)
    #expect(ring.width > 0)
    #expect(isInside(ring, of: testCase.size))
  }

  @Test(arguments: CalendarCellMetricsTests.cases)
  func captionSitsBelowTheRingInsideTheCell(_ testCase: Case) {
    let result = metrics(testCase)
    guard let caption = result.captionRect else {
      // 글자 줄이 없는 시안은 cornerBadge뿐이다.
      #expect(testCase.variant == .cornerBadge)
      return
    }
    #expect(testCase.variant != .cornerBadge)
    #expect(caption.minY >= result.ringRect.maxY)
    #expect(!caption.intersects(result.ringRect))
    #expect(isInside(caption, of: testCase.size))
  }

  /// 46x44, 30x44처럼 좁은 칸에서도 배지 바깥선이 칸 안에 있고, 링의 오른쪽 위에 있다.
  @Test(arguments: CalendarCellMetricsTests.cases)
  func badgeRectIsInsideTheCellOnlyForCornerBadge(_ testCase: Case) {
    let result = metrics(testCase)
    for width in Self.badgeWidths {
      let badge = result.badgeRect(width: width)
      guard testCase.variant == .cornerBadge else {
        #expect(badge == nil, "\(testCase.variant.rawValue)에는 배지가 없다")
        continue
      }
      guard let badge else {
        Issue.record("cornerBadge \(testCase.size)에 폭 \(width) 배지 바깥선이 없다")
        continue
      }
      #expect(badge.width == width)
      #expect(badge.height == CalendarCellMetrics.badgeHeight)
      #expect(isInside(badge, of: testCase.size), "폭 \(width): \(badge)")
      #expect(badge.midX > result.ringRect.midX)
      #expect(badge.midY < result.ringRect.midY)
    }
  }

  @Test(arguments: CalendarCellMetricsTests.cases)
  func ringIsCappedAtMaxDiameter(_ testCase: Case) {
    let ring = metrics(testCase).ringRect
    #expect(ring.width <= CalendarCellMetrics.maxDiameter)
  }

  @Test func ringShrinksOnNarrowCells() {
    for variant in Variant.allCases {
      // 폭과 높이가 모두 넉넉하면 상한(40)까지 커진다.
      let wide = CalendarCellMetrics(cellSize: CGSize(width: 128, height: 80), variant: variant)
      let narrow = CalendarCellMetrics(cellSize: CGSize(width: 30, height: 54), variant: variant)
      #expect(wide.ringRect.width == CalendarCellMetrics.maxDiameter)
      #expect(narrow.ringRect.width < wide.ringRect.width)
      // 칸 폭보다 양옆 4pt씩 작다.
      #expect(narrow.ringRect.width <= 30 - 8)
    }
  }

  @Test(arguments: CalendarCellMetricsTests.cases)
  func lineWidthNeverDropsBelowMinimum(_ testCase: Case) {
    #expect(metrics(testCase).lineWidth >= 2.5)
  }

  // MARK: 배지 글자와 폭

  @Test func badgeLabelCapsAtNinetyNine() {
    #expect(CalendarCellMetrics.badgeLabel(remaining: 1) == "1")
    #expect(CalendarCellMetrics.badgeLabel(remaining: 99) == "99")
    #expect(CalendarCellMetrics.badgeLabel(remaining: 100) == "99")
    #expect(CalendarCellMetrics.badgeLabel(remaining: 1000) == "99")
    // 음수는 0으로 본다.
    #expect(CalendarCellMetrics.badgeLabel(remaining: -3) == "0")
  }

  @Test func badgeWidthIsSixteenForOneDigitAndTwentyTwoOtherwise() {
    #expect(CalendarCellMetrics.badgeWidth(remaining: 0) == 16)
    #expect(CalendarCellMetrics.badgeWidth(remaining: 9) == 16)
    #expect(CalendarCellMetrics.badgeWidth(remaining: 10) == 22)
    #expect(CalendarCellMetrics.badgeWidth(remaining: 99) == 22)
    #expect(CalendarCellMetrics.badgeWidth(remaining: 123) == 22)
  }

  // MARK: 아주 작은 칸

  /// 어떤 칸에서도 음수 크기나 칸 밖 사각형을 내지 않는다.
  @Test(arguments: CalendarCellMetricsTests.tinyCases)
  func tinyCellsNeverEmitNegativeOrOutOfCellRects(_ testCase: Case) {
    let result = metrics(testCase)
    #expect(isInside(result.ringRect, of: testCase.size), "ring \(result.ringRect)")
    #expect(result.ringRect.width == result.ringRect.height)
    if let caption = result.captionRect {
      #expect(isInside(caption, of: testCase.size), "caption \(caption)")
    }
    for width in Self.badgeWidths {
      if let badge = result.badgeRect(width: width) {
        #expect(isInside(badge, of: testCase.size), "badge \(badge)")
      }
    }
    #expect(result.lineWidth >= 0)
    #expect(result.ringFontSize >= 0)
  }

  /// 링 지름이 0 이하면 링도 글자 줄도 배지도 없다.
  @Test(arguments: CalendarCellMetricsTests.tinyCases)
  func noRingMeansNothingElseIsDrawn(_ testCase: Case) {
    let result = metrics(testCase)
    guard !result.hasRing else {
      #expect(result.ringRect.width > 0)
      return
    }
    #expect(result.ringRect.width == 0)
    #expect(result.ringRect.height == 0)
    #expect(result.captionRect == nil)
    #expect(result.lineWidth == 0)
    for width in Self.badgeWidths {
      #expect(result.badgeRect(width: width) == nil)
    }
  }

  @Test func zeroAndTenByTenCellsDrawNothingForCaptionVariants() {
    for size in [CGSize.zero, CGSize(width: 10, height: 10)] {
      for variant in [Variant.countInRing, .ratioBelow] {
        let result = CalendarCellMetrics(cellSize: size, variant: variant)
        #expect(!result.hasRing, "\(variant.rawValue) \(size)")
        #expect(result.captionRect == nil)
      }
    }
    #expect(!CalendarCellMetrics(cellSize: .zero, variant: .cornerBadge).hasRing)
  }

  /// 배지(높이 16)가 칸보다 크면 안 그린다. 칸 밖으로 삐져나가게 맞추지 않는다.
  @Test func badgeThatCannotFitIsNotEmitted() {
    let tenByTen = CalendarCellMetrics(cellSize: CGSize(width: 10, height: 10), variant: .cornerBadge)
    #expect(tenByTen.badgeRect(width: 16) == nil)
    let narrow = CalendarCellMetrics(cellSize: CGSize(width: 15, height: 44), variant: .cornerBadge)
    #expect(narrow.badgeRect(width: 16) == nil)
  }

  // MARK: 미루기 날짜 고르기 칸(dateOnly, 설계 6.2)

  /// 날짜 고르기 칸: 폭 (320 − 32) / 7, 높이 38.
  private static let dateOnlySize = CGSize(width: (320.0 - 32) / 7, height: 38)

  @Test func dateOnlyDrawsOnlyARingCappedAtThirty() {
    let result = CalendarCellMetrics(cellSize: Self.dateOnlySize, variant: .dateOnly)
    // 지름 min(41.1 − 8, 38 − 6, 30) = 30. 글자 줄과 배지는 없고 링이 세로 가운데에 앉는다.
    #expect(result.ringRect.width == 30)
    #expect(result.ringRect.height == 30)
    #expect(result.captionRect == nil)
    #expect(result.badgeRect(width: 16) == nil)
    #expect(result.badgeRect(width: 22) == nil)
    #expect(abs(result.ringRect.midX - Self.dateOnlySize.width / 2) < 1e-9)
    #expect(abs(result.ringRect.midY - 19) < 1e-9)
    #expect(abs(result.ringFontSize - 30 * CalendarCellMetrics.ringFontRatio) < 1e-9)
  }

  @Test func dateOnlyDoesNotReserveACaptionRow() {
    // 같은 칸에서 글자 줄이 있는 B 시안은 위아래 여백과 글자 줄·간격을 빼서 지름이 훨씬 작다(맥은 38 − 6 − 16 − 2 = 14).
    let size = Self.dateOnlySize
    let withCaption =
      38 - 2 * CalendarCellMetrics.verticalMargin - CalendarCellMetrics.captionHeight
      - CalendarCellMetrics.captionGap
    #expect(CalendarCellMetrics(cellSize: size, variant: .ratioBelow).ringRect.width == withCaption)
    #expect(CalendarCellMetrics(cellSize: size, variant: .dateOnly).ringRect.width == 30)
  }

  @Test func dateOnlyRingShrinksWithTheCellButNeverPassesThirty() {
    let wide = CalendarCellMetrics(cellSize: CGSize(width: 128, height: 80), variant: .dateOnly)
    #expect(wide.ringRect.width == CalendarCellMetrics.dateOnlyMaxDiameter)
    #expect(CalendarCellMetrics.dateOnlyMaxDiameter == 30)
    let narrow = CalendarCellMetrics(cellSize: CGSize(width: 30, height: 38), variant: .dateOnly)
    #expect(narrow.ringRect.width == 22)
    let short = CalendarCellMetrics(cellSize: CGSize(width: 41, height: 30), variant: .dateOnly)
    #expect(short.ringRect.width == 24)
  }

  @Test(arguments: CalendarCellMetricsTests.cases + CalendarCellMetricsTests.tinyCases)
  func dateOnlyRectsStayInsideTheCell(_ testCase: Case) {
    let result = CalendarCellMetrics(cellSize: testCase.size, variant: .dateOnly)
    #expect(isInside(result.ringRect, of: testCase.size))
    #expect(result.ringRect.width == result.ringRect.height)
    #expect(result.ringRect.width <= CalendarCellMetrics.dateOnlyMaxDiameter)
    #expect(result.captionRect == nil)
    #expect(result.badgeRect(width: 16) == nil)
    #expect(result.lineWidth >= 0)
  }

  @Test func dateOnlyNeedsNoRingInAnEmptyCell() {
    #expect(!CalendarCellMetrics(cellSize: .zero, variant: .dateOnly).hasRing)
  }

  @Test func dateOnlyIsNotOneOfTheComparisonVariants() {
    // 갤러리의 시안 비교(A·B·C)와 위의 모든 칸 검사는 `allCases`를 돈다. `dateOnly`는 시안이 아니라 날짜 고르기 전용이라 뺀다.
    #expect(Variant.allCases == [.countInRing, .ratioBelow, .cornerBadge])
    #expect(Variant.dateOnly.preferredHeight == 38)
  }

  #if os(macOS)
    /// 링 안 숫자: 30 × 0.46 = 13.8.
    @Test func dateOnlyNumberIsThirteenPointEightOnMac() {
      let result = CalendarCellMetrics(cellSize: Self.dateOnlySize, variant: .dateOnly)
      #expect(abs(result.ringFontSize - 13.8) < 1e-9)
    }
  #endif

  // MARK: 맥 사이드바 달력(설계 5.3)

  #if os(macOS)
    /// 사이드바 칸(폭 (300 − 64) / 7, 높이 50): 글자 줄 16, 지름 min(25.7, 26, 40)을 내린 25, 링 안 숫자 25 × 0.46 = 11.5.
    @Test func sidebarCellKeepsADiameterOf25WithTallerCaption() {
      #expect(CalendarCellMetrics.captionHeight == 16)
      let result = CalendarCellMetrics(cellSize: CGSize(width: (300.0 - 64) / 7, height: 50), variant: .ratioBelow)
      #expect(result.ringRect.width == 25)
      #expect(abs(result.ringFontSize - 11.5) < 1e-9)
      #expect(result.captionRect?.height == 16)
    }

    /// 달력 칸 아래 글자와 배지는 12로 올라간다.
    @Test func calendarCellSmallTextIsTwelve() {
      #expect(CalendarCellMetrics.captionFontSize == 12)
      #expect(CalendarCellMetrics.badgeFontSize == 12)
    }
  #endif
}
