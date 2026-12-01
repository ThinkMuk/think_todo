import Testing

@testable import ThinkTodo

@Suite struct WeekTicksTests {
  @Test func noTodosGiveNoMarks() {
    let ticks = WeekTicks.make(total: 0, done: 0)
    #expect(ticks.marks.isEmpty)
    #expect(!ticks.overflow)
  }

  @Test func doneMarksComeFirst() {
    let ticks = WeekTicks.make(total: 3, done: 1)
    #expect(ticks.marks == [true, false, false])
    #expect(!ticks.overflow)
  }

  @Test func exactlyTheLimitDoesNotOverflow() {
    let ticks = WeekTicks.make(total: 8, done: 8)
    #expect(ticks.marks == Array(repeating: true, count: 8))
    #expect(!ticks.overflow)
  }

  @Test func overTheLimitCutsToLimitMinusOneAndOverflows() {
    let ticks = WeekTicks.make(total: 9, done: 9)
    #expect(ticks.marks == Array(repeating: true, count: 7))
    #expect(ticks.overflow)
  }

  @Test func overflowKeepsTheDoneShareFromTheFront() {
    let ticks = WeekTicks.make(total: 12, done: 3)
    #expect(ticks.marks == [true, true, true, false, false, false, false])
    #expect(ticks.overflow)
  }

  @Test func doneBeyondTheCutIsCapped() {
    let ticks = WeekTicks.make(total: 10, done: 9)
    #expect(ticks.marks == Array(repeating: true, count: 7))
    #expect(ticks.overflow)
  }

  @Test func customLimit() {
    #expect(WeekTicks.make(total: 5, done: 2, limit: 3) == WeekTicks(marks: [true, true], overflow: true))
    #expect(WeekTicks.make(total: 3, done: 1, limit: 3) == WeekTicks(marks: [true, false, false], overflow: false))
  }

  @Test func doneIsClampedIntoZeroAndTotal() {
    #expect(WeekTicks.make(total: 3, done: 5).marks == [true, true, true])
    #expect(WeekTicks.make(total: 3, done: -2).marks == [false, false, false])
  }

  @Test func negativeTotalIsTreatedAsNone() {
    #expect(WeekTicks.make(total: -1, done: 0).marks.isEmpty)
  }
}
