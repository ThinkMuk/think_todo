import SwiftUI
import ThinkTodoCore

/// "날 열기" 요청(홈 화면 위젯의 `thinktodo://day/...`가 `RootView`의 `dayRequest`를 채운다)을 두 루트가 같은 방식으로 받는 규칙.
enum DayRequest {
  /// 요청을 받아 비우고, 열 날짜를 돌려준다. 비어 있으면 건드리지 않고 nil이다.
  /// 받자마자 비워야 같은 날짜가 다시 와도(위젯을 또 누름) 변화로 보인다.
  static func consume(_ request: Binding<CalendarDate?>) -> CalendarDate? {
    guard let date = request.wrappedValue else { return nil }
    request.wrappedValue = nil
    return date
  }
}
