import Foundation

/// 차오르는 원의 채움 높이. 면적이 끝낸 비율과 같아 보이게 하려는 것이다.
/// 높이를 비율 그대로 쓰면 원의 아래쪽이 좁아 1/7이 실제보다 훨씬 작아 보인다.
enum FillLevel {
  /// 원에서 아래부터 채운 활꼴의 넓이 비율(0...1)을 채움 높이(지름 대비 0...1)로 바꾼다. 입력은 0...1로 자른다.
  /// 높이에 대한 넓이는 단조 증가라 이분법으로 푼다(식을 거꾸로 풀 닫힌 꼴이 없다).
  static func height(forAreaFraction fraction: Double) -> Double {
    guard !fraction.isNaN, fraction > 0 else { return 0 }
    guard fraction < 1 else { return 1 }

    var low = 0.0
    var high = 1.0
    // 한 번에 구간이 반으로 준다. 60번이면 배정밀도 끝까지 간다.
    for _ in 0..<60 {
      let middle = (low + high) / 2
      if areaFraction(forHeight: middle) < fraction {
        low = middle
      } else {
        high = middle
      }
    }
    return (low + high) / 2
  }

  /// 높이(지름 대비)만큼 아래부터 찬 활꼴의 넓이 비율. 반지름 1인 원에서 수면까지 중심에서의 부호 있는 거리 x = 1 - 2h를 쓴다.
  private static func areaFraction(forHeight height: Double) -> Double {
    let x = 1 - 2 * height
    return (acos(x) - x * (1 - x * x).squareRoot()) / .pi
  }
}
