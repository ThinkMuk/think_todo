import SwiftUI

/// "빠른 메모 열기" 요청(위젯·딥링크, 맥의 ⌘N이 `RootView`의 `addFocusRequest`를 켠다)을 두 루트가 같은 방식으로 받는 규칙.
enum AddRequest {
  /// 요청 값을 받아 끄고, 열어야 하면 true를 돌려준다. 값이 꺼져 있으면 건드리지 않고 false다.
  /// 받자마자 꺼야 다음 요청(값이 다시 true가 되는 것)이 변화로 보인다.
  static func consume(_ request: Binding<Bool>) -> Bool {
    guard request.wrappedValue else { return false }
    request.wrappedValue = false
    return true
  }
}
