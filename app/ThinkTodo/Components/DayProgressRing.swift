// 달력 칸과 위젯 타깃이 함께 컴파일한다(`project.yml`). SwiftUI·코어·`DesignTokens`·`RingGradient`만 쓴다.
import SwiftUI
import ThinkTodoCore

/// 진행 링. 12시에서 시계 방향, 카테고리 색 그라디언트(`RingGradient`).
/// 색은 `categoryMarkColor(forHex:on: background)`라 어두운 색도 놓인 면 위에서 3:1로 보인다. 트랙은 `track`(기본 `Palette.line`).
/// `progress`가 nil이면 트랙만 그린다.
struct DayProgressRing: View {
  let progress: DayProgress?
  let lineWidth: CGFloat
  /// 링이 놓인 면의 색. 카테고리 색을 이 면 위에서 읽히게 보정하는 기준이다.
  let background: UInt32
  let track: Color

  init(
    progress: DayProgress?, lineWidth: CGFloat, background: UInt32 = DesignTokens.Palette.Hex.canvas,
    track: Color = DesignTokens.Palette.line
  ) {
    self.progress = progress
    self.lineWidth = lineWidth
    self.background = background
    self.track = track
  }

  var body: some View {
    let ring = progress.map { RingGradient($0) }
    ZStack {
      Circle().stroke(track, lineWidth: lineWidth)
      if let ring, ring.fraction > 0 {
        Circle()
          .trim(from: 0, to: ring.fraction)
          .stroke(
            AngularGradient(gradient: gradient(ring), center: .center),
            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
          )
          // 각도 0은 3시 방향이라, 12시에서 시작하도록 선과 그라디언트를 함께 돌린다.
          .rotationEffect(.degrees(-90))
      }
    }
    // 선이 바깥으로 번지지 않게 선 굵기의 절반만큼 안으로 들인다.
    .padding(lineWidth / 2)
  }

  private func gradient(_ ring: RingGradient) -> Gradient {
    var stops = ring.stops.map {
      Gradient.Stop(
        color: DesignTokens.categoryMarkColor(forHex: $0.colorHex, on: background), location: $0.location)
    }
    // 둥근 끝이 12시 앞쪽으로 번지는데 그 자리는 그라디언트의 맨 끝 색이 칠한다. 안 다 한 날은 첫 색으로 닫아 둔다.
    if ring.fraction < 1, let first = stops.first {
      stops.append(Gradient.Stop(color: first.color, location: 1))
    }
    return Gradient(stops: stops)
  }
}
