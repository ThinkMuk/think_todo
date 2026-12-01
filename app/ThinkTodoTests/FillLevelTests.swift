import Foundation
import Testing

@testable import ThinkTodo

@Suite struct FillLevelTests {
  /// 지름 1인 원에서 아래부터 `height`(지름 대비)만큼 찬 활꼴의 넓이 비율. `FillLevel`의 역함수라 식을 따로 적는다.
  private func areaFraction(forHeight height: Double) -> Double {
    let x = 1 - 2 * height  // 반지름을 1로 둔 중심에서 수면까지의 부호 있는 거리
    return (acos(x) - x * (1 - x * x).squareRoot()) / .pi
  }

  @Test func endsAndMiddle() {
    #expect(FillLevel.height(forAreaFraction: 0) == 0)
    #expect(FillLevel.height(forAreaFraction: 1) == 1)
    #expect(abs(FillLevel.height(forAreaFraction: 0.5) - 0.5) < 1e-9)
  }

  @Test func inputIsClampedIntoZeroAndOne() {
    #expect(FillLevel.height(forAreaFraction: -0.3) == 0)
    #expect(FillLevel.height(forAreaFraction: 1.7) == 1)
    #expect(FillLevel.height(forAreaFraction: .nan) == 0)
  }

  @Test func heightGrowsWithTheFraction() {
    var previous = -1.0
    for step in 0...100 {
      let height = FillLevel.height(forAreaFraction: Double(step) / 100)
      #expect(height > previous)
      previous = height
    }
  }

  @Test func symmetricAroundHalf() {
    for fraction in stride(from: 0.0, through: 1.0, by: 0.05) {
      let sum = FillLevel.height(forAreaFraction: fraction) + FillLevel.height(forAreaFraction: 1 - fraction)
      #expect(abs(sum - 1) < 1e-9)
    }
  }

  @Test func heightGivesBackTheAreaFraction() {
    for fraction in [0.001, 1.0 / 7, 2.0 / 7, 0.3, 0.5, 5.0 / 7, 6.0 / 7, 0.999] {
      let height = FillLevel.height(forAreaFraction: fraction)
      #expect(abs(areaFraction(forHeight: height) - fraction) < 1e-6)
    }
  }

  /// 원의 아래쪽은 좁아서, 면적으로 1/7을 채우려면 높이는 1/7보다 높아야 한다(위쪽은 반대).
  @Test func lowerHalfNeedsMoreHeightThanAreaAndUpperHalfLess() {
    #expect(FillLevel.height(forAreaFraction: 1.0 / 7) > 1.0 / 7)
    #expect(FillLevel.height(forAreaFraction: 6.0 / 7) < 6.0 / 7)
  }
}
