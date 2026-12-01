import Foundation
import SwiftUI

/// 앱이 URL로 열릴 때 할 일. 지금은 `thinktodo://add`(오늘 탭으로 가서 빠른 메모를 연다) 하나뿐이다.
/// 잠금화면 위젯이 이 주소로 앱을 연다.
enum AppDeepLink: Equatable {
  case add

  /// URL 주소 규칙(scheme 이름은 `project.yml`의 URL types와 같아야 한다).
  static let scheme = "thinktodo"

  /// scheme이 `thinktodo`, 호스트가 `add`, 경로가 없거나 `/`뿐인 주소만 받는다(대소문자는 가리지 않는다).
  /// 다른 호스트·경로·사용자·포트가 붙은 주소는 nil이라 무시한다. 질의(`?...`)와 조각(`#...`)은 쓰지 않으므로 있어도 받는다.
  init?(url: URL) {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.scheme?.lowercased() == Self.scheme,
      parts.host?.lowercased() == "add",
      parts.path.isEmpty || parts.path == "/",
      parts.user == nil, parts.password == nil, parts.port == nil
    else { return nil }
    self = .add
  }
}

extension EnvironmentValues {
  /// "빠른 메모를 열어 달라"는 요청. 딥링크가 켜고(맥은 앱 메뉴의 ⌘N도), 받는 쪽(`PhoneRoot`, `MacRoot`)이 받자마자 끄고(`AddRequest`) 오늘로 옮겨 빠른 메모를 연다.
  /// 오늘이 아닌 목록(달력의 고른 날)은 이 값을 받지 않는다.
  @Entry var addFocusRequest: Binding<Bool> = .constant(false)

  /// 켜져 있는 동안 오늘 목록(`TodayBriefingList`)은 오류 알림을 미룬다(`PhoneRoot`·`MacRoot`가 빠른 메모 시트가 화면에 있는 동안 켠다).
  /// 시트가 직접 저장 실패 알림을 보이므로, 같은 오류를 목록이 시트 밑에서 또 띄우다 시트를 닫아 버리지 않게 한다.
  @Entry var defersErrorAlert: Bool = false
}
