import Testing

@testable import ThinkTodo

@Suite struct FillStateTests {
  @Test func noTodosIsEmpty() {
    #expect(FillState.make(done: 0, total: 0) == .empty)
    #expect(FillState.make(done: 3, total: 0) == .empty)
    #expect(FillState.make(done: 0, total: -1) == .empty)
  }

  @Test func someDoneIsProgress() {
    #expect(FillState.make(done: 0, total: 7) == .progress(0))
    #expect(FillState.make(done: 2, total: 7) == .progress(2.0 / 7.0))
    #expect(FillState.make(done: 6, total: 7) == .progress(6.0 / 7.0))
  }

  @Test func allDoneIsComplete() {
    #expect(FillState.make(done: 7, total: 7) == .complete)
    #expect(FillState.make(done: 1, total: 1) == .complete)
  }

  @Test func doneBeyondTotalIsComplete() {
    #expect(FillState.make(done: 9, total: 7) == .complete)
  }

  @Test func negativeDoneIsZeroProgress() {
    #expect(FillState.make(done: -2, total: 7) == .progress(0))
  }
}
