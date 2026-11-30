import ThinkTodoCore

/// 진행 링에 칠할 색의 배치. 완료한 만큼(`0...fraction`)을 카테고리별 완료 수에 비례해 나누고,
/// 각 구간의 가운데에 그 카테고리 색을 둔다. 정지점은 링 전체(0...1)를 기준으로 한 위치다.
struct RingGradient: Equatable {
  struct Stop: Equatable {
    /// `nil`은 미분류.
    let colorHex: String?
    let location: Double
  }

  /// 링을 채울 비율, `done / total`.
  let fraction: Double
  /// 완료가 없으면 비어 있다.
  let stops: [Stop]

  init(_ progress: DayProgress) {
    let done = progress.done
    guard progress.total > 0, done > 0, let first = progress.segments.first, let last = progress.segments.last else {
      fraction = 0
      stops = []
      return
    }
    fraction = Double(done) / Double(progress.total)

    // 위치는 정수 비율을 한 번만 나눠 구한다(곱셈 뒤 나눗셈으로 오차를 쌓지 않는다).
    var stops = [Stop(colorHex: first.colorHex, location: 0)]
    var finished = 0
    for segment in progress.segments {
      let center = Double(2 * finished + segment.done) / Double(2 * progress.total)
      stops.append(Stop(colorHex: segment.colorHex, location: center))
      finished += segment.done
    }
    // 다 한 날은 끝을 첫 색으로 닫아 12시 이음매가 보이지 않게 한다.
    let closing = fraction == 1 ? first : last
    stops.append(Stop(colorHex: closing.colorHex, location: fraction))
    self.stops = stops
  }
}
