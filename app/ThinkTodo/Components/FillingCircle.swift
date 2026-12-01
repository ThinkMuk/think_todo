import SwiftUI

/// 차오르는 원. 오늘 끝낸 만큼 원 안이 아래에서부터 물처럼 찬다(호가 도는 링이 아니다. 링은 달력 칸의 `DayProgressRing`).
/// - 없음(전체 0): 점선 테두리와 가운데 "–".
/// - 진행: `line` 테두리 위에 `brand` 면이 차오르고 수면에 `brandBright` 선, 가운데는 끝낸 수.
/// - 모두 끝냄: 원 전체가 `brandBright`이고 가운데에 어두운 체크.
/// 채움 높이는 면적이 끝낸 비율과 같아 보이게 `FillLevel`로 정한다. 읽는 쪽에는 접근성 요소 하나다.
struct FillingCircle: View {
  private let done: Int
  private let total: Int
  private let diameter: CGFloat
  private let accessibilityName: String

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// 테두리와 수면 선 굵기.
  private static var outlineWidth: CGFloat { 2 }
  private static var waterlineWidth: CGFloat { 1.5 }

  init(done: Int, total: Int, diameter: CGFloat = 64, accessibilityName: String = "오늘 진행") {
    self.done = done
    self.total = total
    self.diameter = diameter
    self.accessibilityName = accessibilityName
  }

  private var state: FillState { FillState.make(done: done, total: total) }

  /// 채움 높이(지름 대비 0...1).
  private var level: Double {
    switch state {
    case .empty: 0
    case .progress(let fraction): FillLevel.height(forAreaFraction: fraction)
    case .complete: 1
    }
  }

  private var isComplete: Bool { state == .complete }
  private var isEmpty: Bool { state == .empty }

  /// 읽어 주는 값. "7개 중 2개 완료" / "할 일 없음" / "7개 모두 완료".
  static func valueText(done: Int, total: Int) -> String {
    switch FillState.make(done: done, total: total) {
    case .empty: "할 일 없음"
    case .progress: "\(total)개 중 \(max(done, 0))개 완료"
    case .complete: "\(total)개 모두 완료"
    }
  }

  var body: some View {
    ZStack {
      outline
      // 면은 테두리 위에 덮어, 찬 곳은 초록이 가장자리까지 가고 빈 곳만 테두리 색이 남게 한다.
      WaterShape(level: level)
        .fill(DesignTokens.Palette.brand)
        .clipShape(Circle())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: level)
      WaterlineShape(level: level, thickness: Self.waterlineWidth)
        .fill(DesignTokens.Palette.brandBright)
        .clipShape(Circle())
        .opacity(level > 0 && !isComplete ? 1 : 0)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: level)
      Circle()
        .fill(DesignTokens.Palette.brandBright)
        .opacity(isComplete ? 1 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: isComplete)
      center
    }
    .frame(width: diameter, height: diameter)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityName)
    .accessibilityValue(Self.valueText(done: done, total: total))
  }

  @ViewBuilder
  private var outline: some View {
    if isEmpty {
      Circle()
        .strokeBorder(
          DesignTokens.Palette.line, style: StrokeStyle(lineWidth: Self.outlineWidth, dash: [3, 3]))
    } else {
      Circle().strokeBorder(DesignTokens.Palette.line, lineWidth: Self.outlineWidth)
    }
  }

  /// 가운데: 없음은 "–", 모두 끝냄은 체크, 그 밖에는 끝낸 수.
  @ViewBuilder
  private var center: some View {
    if isEmpty {
      Text("–")
        .font(DesignTokens.Typography.number)
        .foregroundStyle(DesignTokens.Palette.textMuted)
    } else if isComplete {
      // 글자 크기가 아니라 원 지름에 비례해 그린다.
      Image(systemName: "checkmark")
        .font(.system(size: diameter * 0.4, weight: .bold))
        .foregroundStyle(DesignTokens.Palette.canvas)
    } else {
      Text("\(max(done, 0))")
        .font(DesignTokens.Typography.number)
        .monospacedDigit()
        .minimumScaleFactor(0.6)
        .lineLimit(1)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .padding(.horizontal, Self.outlineWidth * 2)
    }
  }
}

/// 아래에서 `level`(0...1)만큼 찬 사각형. 수면이 오르내릴 때 `level`이 움직이도록 `animatableData`로 낸다.
private struct WaterShape: Shape {
  var level: Double

  var animatableData: Double {
    get { level }
    set { level = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let height = rect.height * min(max(level, 0), 1)
    return Path(CGRect(x: rect.minX, y: rect.maxY - height, width: rect.width, height: height))
  }
}

/// 수면의 평평한 선. `WaterShape`의 맨 위에서 `thickness`만큼.
private struct WaterlineShape: Shape {
  var level: Double
  let thickness: CGFloat

  var animatableData: Double {
    get { level }
    set { level = newValue }
  }

  func path(in rect: CGRect) -> Path {
    let top = rect.maxY - rect.height * min(max(level, 0), 1)
    return Path(CGRect(x: rect.minX, y: top, width: rect.width, height: thickness))
  }
}

#Preview("차오르는 원") {
  HStack(spacing: DesignTokens.Space.md) {
    FillingCircle(done: 0, total: 0)
    FillingCircle(done: 0, total: 7)
    FillingCircle(done: 2, total: 7)
    FillingCircle(done: 6, total: 7)
    FillingCircle(done: 7, total: 7)
  }
  .padding(DesignTokens.Space.md)
  .background(DesignTokens.Palette.canvas)
}
