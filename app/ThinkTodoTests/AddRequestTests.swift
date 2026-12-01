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

  /// 맥의 ⌘N(앱 메뉴)과 딥링크가 같은 요청 하나를 켠다. 어느 쪽이 먼저든, 연달아 와도 열어야 할 요청으로 두 번 다 보인다.
  @Test func commandAndDeepLinkShareOneRequest() {
    let box = Box(false)
    let request = box.binding
    request.wrappedValue = true  // ⌘N
    #expect(AddRequest.consume(request))
    request.wrappedValue = true  // 딥링크
    #expect(AddRequest.consume(request))
    #expect(!box.value)
  }
}
