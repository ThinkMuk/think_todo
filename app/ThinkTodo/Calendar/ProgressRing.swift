import SwiftUI
import ThinkTodoCore

/// 달력 날짜 칸에 붙이는 진행 링. 12시에서 시계 방향으로 완료한 만큼 칠하고, 색은 카테고리 완료 수 비율로 나뉜다.
struct ProgressRing: View {
  let progress: DayProgress
  let lineWidth: CGFloat

  init(progress: DayProgress, lineWidth: CGFloat = 3) {
    self.progress = progress
    self.lineWidth = lineWidth
  }

  var body: some View {
    let ring = RingGradient(progress)
    ZStack {
      Circle().stroke(DesignTokens.Palette.line, lineWidth: lineWidth)
      if ring.fraction > 0 {
        Circle()
          .trim(from: 0, to: ring.fraction)
          .stroke(
            AngularGradient(gradient: Self.gradient(ring), center: .center),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
          )
          // 각도 0은 3시 방향이라, 12시에서 시작하도록 선과 그라디언트를 함께 돌린다.
          .rotationEffect(.degrees(-90))
      }
    }
    // 선이 바깥으로 번지지 않게 선 굵기의 절반만큼 안으로 들인다.
    .padding(lineWidth / 2)
  }

  private static func gradient(_ ring: RingGradient) -> Gradient {
    var stops = ring.stops.map {
      Gradient.Stop(color: DesignTokens.categoryMarkColor(forHex: $0.colorHex), location: $0.location)
    }
    // 둥근 끝이 12시 앞쪽으로 번지는데 그 자리는 그라디언트의 맨 끝 색이 칠한다. 안 다 한 날은 첫 색으로 닫아 둔다.
    if ring.fraction < 1, let first = stops.first {
      stops.append(Gradient.Stop(color: first.color, location: 1))
    }
    return Gradient(stops: stops)
  }
}
