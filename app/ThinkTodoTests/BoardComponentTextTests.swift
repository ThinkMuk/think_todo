import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 맥 보드 부품이 읽어 주는 글. 화면 없이 확인한다.
@Suite struct BoardComponentTextTests {
  @Test func fillingCircleValueFollowsTheThreeStates() {
    #expect(FillingCircle.valueText(done: 0, total: 0) == "할 일 없음")
    #expect(FillingCircle.valueText(done: 0, total: 7) == "7개 중 0개 완료")
    #expect(FillingCircle.valueText(done: 2, total: 7) == "7개 중 2개 완료")
    #expect(FillingCircle.valueText(done: 7, total: 7) == "7개 모두 완료")
    // 끝낸 수가 전체를 넘어도 모두 끝낸 것으로 읽는다.
    #expect(FillingCircle.valueText(done: 8, total: 7) == "7개 모두 완료")
  }
}
