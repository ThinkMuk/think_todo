import SwiftUI
import ThinkTodoCore

/// 달력 칸 안에서 링·날짜·보조 숫자가 놓일 자리. 칸 크기만으로 정해지는 순수 계산이다.
/// 링 지름이 0 이하(칸이 너무 작음)면 링·글자 줄·배지가 모두 없다(`hasRing == false`). 내는 사각형은 늘 칸 안에 있고 음수가 없다.
struct CalendarCellMetrics: Equatable {
  // 맥은 달력 글자가 12라 글자 줄이 16이고 링 안 숫자도 조금 크다(설계 5.2, 5.3). iOS 값은 그대로다.
  #if os(macOS)
    /// 링 아래 글자 줄의 높이.
    static let captionHeight: CGFloat = 16
    /// 링 안 숫자 크기 ÷ 링 지름.
    static let ringFontRatio: CGFloat = 0.46
    /// 링 아래 글자의 크기.
    static let captionFontSize: CGFloat = 12
    /// 배지 글자의 크기.
    static let badgeFontSize: CGFloat = 12
  #else
    /// 링 아래 글자 줄의 높이.
    static let captionHeight: CGFloat = 14
    /// 링 안 숫자 크기 ÷ 링 지름.
    static let ringFontRatio: CGFloat = 0.42
    /// 링 아래 글자의 크기.
    static let captionFontSize: CGFloat = 11
    /// 배지 글자의 크기.
    static let badgeFontSize: CGFloat = 11
  #endif
  /// 위아래 여백(각각).
  static let verticalMargin: CGFloat = 3
  /// 링과 글자 줄 사이.
  static let captionGap: CGFloat = 2
  /// 링 지름의 상한.
  static let maxDiameter: CGFloat = 40
  /// `dateOnly`(미루기 날짜 고르기)의 링 지름 상한.
  static let dateOnlyMaxDiameter: CGFloat = 30
  /// 배지 높이.
  static let badgeHeight: CGFloat = 16
  /// 배지 글자에 쓰는 개수의 상한. 넘으면 이 값으로 적는다.
  static let badgeMaxCount = 99

  let cellSize: CGSize
  /// 정사각형. `midX`는 항상 `cellSize.width / 2`다. 지름이 0 이하면 크기 0.
  let ringRect: CGRect
  let lineWidth: CGFloat
  /// 링 아래 글자 줄(`countInRing`: 날짜, `ratioBelow`: 완료/전체). `cornerBadge`이거나 링이 없으면 nil.
  let captionRect: CGRect?
  /// `cornerBadge`만: 링의 1~2시 방향(1시 반) 테두리 위. 배지의 놓고 싶은 중심이며 칸 안으로 맞추기 전 값이다.
  private let badgeAnchor: CGPoint?
  /// 링 안 숫자의 글자 크기(지름 비례).
  let ringFontSize: CGFloat

  /// 그릴 링이 있는가. 칸이 너무 작으면 false이고, 그 칸은 아무것도 그리지 않는다.
  var hasRing: Bool { ringRect.width > 0 }

  init(cellSize: CGSize, variant: CalendarDayCell.Variant) {
    let width = max(0, cellSize.width)
    let height = max(0, cellSize.height)
    self.cellSize = CGSize(width: width, height: height)
    // `cornerBadge`와 `dateOnly`는 글자 줄이 없어 그 자리를 빼지 않는다.
    let hasCaption = variant != .cornerBadge && variant != .dateOnly
    let maxDiameter = variant == .dateOnly ? Self.dateOnlyMaxDiameter : Self.maxDiameter
    // 글자 줄이 있으면 그 높이와 간격까지 뺀다.
    let reserved =
      2 * Self.verticalMargin + (hasCaption ? Self.captionHeight + Self.captionGap : 0)
    let diameter = max(0, min(width - 8, height - reserved, maxDiameter).rounded(.down))

    guard diameter > 0 else {
      ringRect = CGRect(x: width / 2, y: height / 2, width: 0, height: 0)
      lineWidth = 0
      ringFontSize = 0
      captionRect = nil
      badgeAnchor = nil
      return
    }

    // 링(과 글자 줄)을 세로로 가운데에 둔다. 지름이 폭에 막혀 줄어든 칸에서도 위아래 여백이 같다.
    let groupHeight = diameter + (hasCaption ? Self.captionGap + Self.captionHeight : 0)
    let top = max(0, (height - groupHeight) / 2)
    let ring = CGRect(x: width / 2 - diameter / 2, y: top, width: diameter, height: diameter)

    ringRect = ring
    lineWidth = max(2.5, diameter * 0.09)
    ringFontSize = diameter * Self.ringFontRatio
    captionRect =
      hasCaption
      ? CGRect(x: 0, y: ring.maxY + Self.captionGap, width: width, height: Self.captionHeight) : nil
    if variant == .cornerBadge {
      let offset = diameter / 2 * 0.5.squareRoot()
      badgeAnchor = CGPoint(x: ring.midX + offset, y: ring.midY - offset)
    } else {
      badgeAnchor = nil
    }
  }

  /// 배지 글자. `badgeMaxCount`를 넘으면 그 값으로 적는다.
  static func badgeLabel(remaining: Int) -> String {
    String(min(max(0, remaining), badgeMaxCount))
  }

  /// 배지 폭. 한 자리는 16(원), 두 자리 이상은 22.
  static func badgeWidth(remaining: Int) -> CGFloat {
    badgeLabel(remaining: remaining).count >= 2 ? 22 : 16
  }

  /// 배지 바깥선. 링 1시 반 자리를 중심으로 하되 x·y를 칸 안으로 맞춘다.
  /// `cornerBadge`가 아니거나 링이 없거나, 배지가 칸보다 커서 안에 못 들어가면 nil(그리지 않는다).
  func badgeRect(width: CGFloat) -> CGRect? {
    guard let anchor = badgeAnchor, width > 0, width <= cellSize.width, Self.badgeHeight <= cellSize.height else {
      return nil
    }
    let x = min(max(0, anchor.x - width / 2), cellSize.width - width)
    let y = min(max(0, anchor.y - Self.badgeHeight / 2), cellSize.height - Self.badgeHeight)
    return CGRect(x: x, y: y, width: width, height: Self.badgeHeight)
  }
}

/// 달력 한 칸. 진행 링과 날짜를 시안(`Variant`)에 따라 놓는다. 칸 자체는 높이를 정하지 않는다(쓰는 쪽이 `.frame(height: variant.preferredHeight)`).
struct CalendarDayCell: View {
  enum Variant: String, CaseIterable {
    /// A: 링 안에 남은 개수(다 하면 체크), 날짜는 링 아래.
    case countInRing
    /// B: 링 안에 날짜, 링 아래 작은 `완료/전체`.
    case ratioBelow
    /// C: 링 안에 날짜, 링 오른쪽 위 배지에 남은 개수.
    case cornerBadge
    /// 링과 링 안 날짜만(글자 줄·배지 없음, 링 지름 상한 30). 미루기 날짜 고르기(`PostponeDatePicker`)의 칸이다.
    case dateOnly

    /// 시안 비교(A·B·C)용 목록. `dateOnly`는 시안이 아니라 날짜 고르기 전용이라 뺀다(갤러리와 칸 계산 검사가 이 목록을 돈다).
    static let allCases: [Variant] = [.countInRing, .ratioBelow, .cornerBadge]

    var title: String {
      switch self {
      case .countInRing: "A. 링 안 개수 · 날짜 아래"
      case .ratioBelow: "B. 링 안 날짜 · 완료/전체 아래"
      case .cornerBadge: "C. 링 안 날짜 · 오른쪽 위 배지"
      case .dateOnly: "D. 링 안 날짜만 · 날짜 고르기"
      }
    }

    var preferredHeight: CGFloat {
      switch self {
      case .countInRing, .ratioBelow: 54
      case .cornerBadge: 44
      case .dateOnly: 38
      }
    }
  }

  /// 고를 수 있는 날인가(미루기 날짜 고르기). 기본 `.normal`은 사이드바·iOS 달력과 같은 모습이다.
  enum Availability: Equatable {
    case normal
    /// 원래 날짜: 링 자리에 textMuted 점선 원, 숫자 textMuted. 고를 수 없다.
    case origin
    /// 고를 수 없는 날(오늘 이전): 숫자와 링을 불투명도 35%로 그린다.
    case disabled
  }

  /// 이웃 달 칸과 고를 수 없는 날의 불투명도.
  static let dimmedOpacity: CGFloat = 0.35

  let day: Int
  let progress: DayProgress?
  let variant: Variant
  let isToday: Bool
  let isSelected: Bool
  let isOutsideMonth: Bool
  let availability: Availability

  init(
    day: Int, progress: DayProgress?, variant: Variant, isToday: Bool = false, isSelected: Bool = false,
    isOutsideMonth: Bool = false, availability: Availability = .normal
  ) {
    self.day = day
    self.progress = progress
    self.variant = variant
    self.isToday = isToday
    self.isSelected = isSelected
    self.isOutsideMonth = isOutsideMonth
    self.availability = availability
  }

  /// 남은 개수. 완료가 전체보다 많아도 음수가 되지 않는다.
  private var remaining: Int { progress.map { max(0, $0.total - $0.done) } ?? 0 }
  private var isAllDone: Bool { progress.map { $0.total > 0 && $0.done == $0.total } ?? false }

  /// 링이 놓인 면. 선택된 날은 selectedFill 위다.
  private var ringBackground: UInt32 {
    isSelected ? DesignTokens.Palette.Hex.selectedFill : DesignTokens.Palette.Hex.canvas
  }

  /// 선택된 날은 트랙(line)이 selectedFill에 묻혀 안 보이므로 한 단계 진한 lineStrong을 반투명으로 쓴다.
  private var ringTrack: Color {
    isSelected ? DesignTokens.Palette.lineStrong.opacity(0.5) : DesignTokens.Palette.line
  }

  var body: some View {
    GeometryReader { proxy in
      let metrics = CalendarCellMetrics(cellSize: proxy.size, variant: variant)
      ZStack(alignment: .topLeading) {
        if isSelected {
          // 칸 전체에서 네 변 모두 2pt 안쪽인 둥근 사각형 하나.
          RoundedRectangle(cornerRadius: DesignTokens.Radius.control)
            .fill(DesignTokens.Palette.selectedFill)
            .padding(2)
        }
        // 칸이 너무 작아 링 지름이 0 이하면 링·글자·배지 모두 그리지 않는다.
        if metrics.hasRing {
          // 링과 링 안 글자는 같은 ZStack에 넣고 칸에서 구한 자리에 놓는다. 고정 크기로 놓지 않는다.
          ZStack {
            ringBackdrop(metrics)
            ringLabel(metrics)
          }
          .frame(width: metrics.ringRect.width, height: metrics.ringRect.height)
          .position(x: metrics.ringRect.midX, y: metrics.ringRect.midY)
          if let rect = metrics.captionRect {
            caption
              .frame(width: rect.width, height: rect.height)
              .position(x: rect.midX, y: rect.midY)
          }
          // 이웃 달 칸에는 배지를 달지 않는다.
          if remaining > 0, !isOutsideMonth,
            let rect = metrics.badgeRect(width: CalendarCellMetrics.badgeWidth(remaining: remaining))
          {
            badge
              .frame(width: rect.width, height: rect.height)
              .position(x: rect.midX, y: rect.midY)
          }
        }
      }
      .frame(width: proxy.size.width, height: proxy.size.height)
    }
    .opacity(isOutsideMonth || availability == .disabled ? Self.dimmedOpacity : 1)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  // MARK: 링

  /// 링 자리의 바탕. 원래 날짜는 링 대신 textMuted 점선 원이다. 할 일이 없는 날은 A만 점선 원으로 빈 자리를 보이고, B·C·D는 아무것도 그리지 않는다.
  @ViewBuilder
  private func ringBackdrop(_ metrics: CalendarCellMetrics) -> some View {
    if availability == .origin {
      Circle()
        .inset(by: 0.75)
        .stroke(DesignTokens.Palette.textMuted, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
    } else if progress != nil {
      DayProgressRing(
        progress: progress, lineWidth: metrics.lineWidth, background: ringBackground, track: ringTrack)
    } else if variant == .countInRing {
      Circle()
        .inset(by: 0.75)
        .stroke(ringTrack, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
    }
  }

  /// 링 안 글자. 링 안쪽 폭을 넘지 않게 줄인다.
  @ViewBuilder
  private func ringLabel(_ metrics: CalendarCellMetrics) -> some View {
    let innerWidth = max(0, metrics.ringRect.width - metrics.lineWidth * 2 - 4)
    switch variant {
    case .countInRing:
      if progress != nil {
        if isAllDone {
          Image(systemName: "checkmark")
            .font(.system(size: metrics.ringFontSize, weight: .bold))
            .foregroundStyle(DesignTokens.Palette.done)
        } else {
          ringNumber("\(remaining)", color: DesignTokens.Palette.textPrimary, metrics: metrics, width: innerWidth)
        }
      }
    case .ratioBelow, .cornerBadge, .dateOnly:
      ringNumber("\(day)", color: dayNumberColor, metrics: metrics, width: innerWidth)
    }
  }

  /// 링 안 날짜 숫자 색: 원래 날짜는 textMuted, 오늘은 highlight, 나머지는 textPrimary.
  private var dayNumberColor: Color {
    if availability == .origin { return DesignTokens.Palette.textMuted }
    return isToday ? DesignTokens.Palette.highlight : DesignTokens.Palette.textPrimary
  }

  private func ringNumber(_ text: String, color: Color, metrics: CalendarCellMetrics, width: CGFloat) -> some View {
    Text(text)
      .font(.system(size: metrics.ringFontSize, weight: .bold, design: .rounded))
      .monospacedDigit()
      .minimumScaleFactor(0.6)
      .lineLimit(1)
      .foregroundStyle(color)
      .frame(width: width)
  }

  // MARK: 링 밖 글자

  /// 링 아래 글자 줄. A는 날짜, B는 `완료/전체`(할 일이 없으면 비운다).
  /// 달력 칸 안의 글자는 칸 크기에 묶여 있어(글자 줄 높이가 14로 고정) 글자 크기 설정을 따르지 않는 고정 크기다. 링 안 숫자와 같은 예외다.
  @ViewBuilder
  private var caption: some View {
    switch variant {
    case .countInRing:
      Text("\(day)")
        .font(.system(size: CalendarCellMetrics.captionFontSize, weight: .semibold))
        .fontWeight(isToday ? .bold : .semibold)
        .foregroundStyle(isToday ? DesignTokens.Palette.highlight : DesignTokens.Palette.textSecondary)
        .captionStyle()
    case .ratioBelow:
      if let progress {
        Text("\(progress.done)/\(progress.total)")
          .font(.system(size: CalendarCellMetrics.captionFontSize, weight: .semibold))
          .monospacedDigit()
          .foregroundStyle(isAllDone ? DesignTokens.Palette.done : DesignTokens.Palette.textSecondary)
          .captionStyle()
      }
    case .cornerBadge, .dateOnly:
      EmptyView()
    }
  }

  /// 남은 개수 배지. 크기는 호출하는 쪽이 `badgeRect`에서 받은 바깥선으로 정한다(높이 16, 폭 16 또는 22).
  /// 칸 안의 글자라 글자 크기 설정을 따르지 않는 고정 크기다. 99를 넘으면 99로 적는다.
  private var badge: some View {
    Text(CalendarCellMetrics.badgeLabel(remaining: remaining))
      .font(.system(size: CalendarCellMetrics.badgeFontSize, weight: .bold, design: .rounded))
      .monospacedDigit()
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      .foregroundStyle(DesignTokens.Palette.onHighlight)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(DesignTokens.Palette.highlight, in: Capsule())
  }

  // MARK: 접근성

  private var accessibilityText: String {
    if variant == .dateOnly {
      return Self.dateOnlyAccessibilityName(
        dateText: "\(day)일", isToday: isToday, availability: availability, isSelected: isSelected)
    }
    var text = isToday ? "오늘, " : ""
    text += "\(day)일"
    if let progress { text += ", \(progress.total)개 중 \(progress.done)개 완료" }
    return text
  }

  /// 날짜 고르기 칸의 접근성 이름: "오늘, 12월 2일", "원래 날짜, 12월 5일, 고를 수 없음", "12월 9일, 고름".
  /// 원래 날짜가 오늘이면 "원래 날짜" 쪽을 말한다. 진행 개수는 말하지 않는다.
  static func dateOnlyAccessibilityName(
    dateText: String, isToday: Bool, availability: Availability, isSelected: Bool
  ) -> String {
    var text = dateText
    if availability == .origin {
      text = "원래 날짜, " + text
    } else if isToday {
      text = "오늘, " + text
    }
    if availability != .normal {
      text += ", 고를 수 없음"
    } else if isSelected {
      text += ", 고름"
    }
    return text
  }
}

extension View {
  /// 달력 칸 글자 줄: 폭 전체, 가운데 정렬, 한 줄.
  fileprivate func captionStyle() -> some View {
    lineLimit(1)
      .minimumScaleFactor(0.7)
      .frame(maxWidth: .infinity, alignment: .center)
  }
}
