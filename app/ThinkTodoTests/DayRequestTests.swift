import SwiftUI
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 두 루트(`PhoneRoot`, `MacRoot`)가 쓰는 "날 열기 요청" 받기: 받자마자 비우고, 열 날짜가 있을 때만 그 날짜를 돌려준다.
@MainActor @Suite struct DayRequestTests {
  @MainActor final class Box {
    var value: CalendarDate?
    init(_ value: CalendarDate?) { self.value = value }
    var binding: Binding<CalendarDate?> { Binding(get: { self.value }, set: { self.value = $0 }) }
  }

  private let dec4 = CalendarDate(year: 2026, month: 12, day: 4)
  private let dec9 = CalendarDate(year: 2026, month: 12, day: 9)

  @Test func consumeReturnsTheDateAndClearsTheRequest() {
    let box = Box(dec4)
    #expect(DayRequest.consume(box.binding) == dec4)
    #expect(box.value == nil)
  }

  @Test func consumeIgnoresAnIdleRequest() {
    let box = Box(nil)
    #expect(DayRequest.consume(box.binding) == nil)
    #expect(box.value == nil)
  }

  /// 같은 날짜가 다시 와도 비었다가 채워지는 변화라 다시 보인다(위젯을 두 번 누른 경우).
  @Test func sameDateRequestedAgainIsSeenAgain() {
    let box = Box(dec4)
    #expect(DayRequest.consume(box.binding) == dec4)
    box.value = dec4
    #expect(DayRequest.consume(box.binding) == dec4)
    #expect(box.value == nil)
  }

  /// 받기 전에 요청이 두 번 오면 마지막 날짜가 남는다.
  @Test func laterRequestReplacesAnUnreadOne() {
    let box = Box(dec4)
    box.value = dec9
    #expect(DayRequest.consume(box.binding) == dec9)
    #expect(box.value == nil)
  }
}
