import SwiftUI
import Testing

@testable import ThinkTodo

/// 두 루트(`PhoneRoot`, `MacRoot`)가 쓰는 "추가 요청" 받기: 받자마자 끄고, 열어야 할 때만 true를 돌려준다.
@MainActor @Suite struct AddRequestTests {
  /// 바인딩이 읽고 쓰는 값을 든다.
  @MainActor final class Box {
    var value: Bool
    init(_ value: Bool) { self.value = value }
    var binding: Binding<Bool> { Binding(get: { self.value }, set: { self.value = $0 }) }
  }

  @Test func consumeTurnsTheRequestOff() {
    let box = Box(true)
    #expect(AddRequest.consume(box.binding))
    #expect(!box.value)
  }

  @Test func consumeIgnoresAnIdleRequest() {
    let box = Box(false)
    #expect(!AddRequest.consume(box.binding))
    #expect(!box.value)
  }

  @Test func secondRequestIsSeenAgain() {
    let box = Box(true)
    #expect(AddRequest.consume(box.binding))
    box.value = true
    #expect(AddRequest.consume(box.binding))
    #expect(!box.value)
  }
}
