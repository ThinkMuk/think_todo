import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct RingGradientTests {
  private let a = "#AAAAAA"
  private let b = "#BBBBBB"

  private func stop(_ colorHex: String?, _ location: Double) -> RingGradient.Stop {
    RingGradient.Stop(colorHex: colorHex, location: location)
  }

  @Test func partialProgressSplitsSegmentsAndEndsOnLastColor() {
    let progress = DayProgress(
      total: 4, segments: [.init(colorHex: a, done: 1), .init(colorHex: b, done: 1)])
    let gradient = RingGradient(progress)
    #expect(gradient.fraction == 0.5)
    #expect(gradient.stops == [stop(a, 0), stop(a, 0.125), stop(b, 0.375), stop(b, 0.5)])
  }

  /// 다 한 날은 끝을 첫 색으로 닫아 이음매가 없다.
  @Test func completedDayClosesOnFirstColor() {
    let progress = DayProgress(
      total: 4, segments: [.init(colorHex: a, done: 2), .init(colorHex: b, done: 2)])
    let gradient = RingGradient(progress)
    #expect(gradient.fraction == 1)
    #expect(gradient.stops == [stop(a, 0), stop(a, 0.25), stop(b, 0.75), stop(a, 1)])
  }

  @Test func singleColorCompletedDay() {
    let progress = DayProgress(total: 3, segments: [.init(colorHex: a, done: 3)])
    let gradient = RingGradient(progress)
    #expect(gradient.fraction == 1)
    #expect(gradient.stops == [stop(a, 0), stop(a, 0.5), stop(a, 1)])
  }

  @Test func uncategorizedSegmentKeepsNilColor() {
    let progress = DayProgress(total: 2, segments: [.init(colorHex: nil, done: 1)])
    let gradient = RingGradient(progress)
    #expect(gradient.fraction == 0.5)
    #expect(gradient.stops == [stop(nil, 0), stop(nil, 0.25), stop(nil, 0.5)])
  }

  @Test func noCompletionHasNoStops() {
    let progress = DayProgress(total: 2, segments: [])
    let gradient = RingGradient(progress)
    #expect(gradient.fraction == 0)
    #expect(gradient.stops.isEmpty)
  }
}
