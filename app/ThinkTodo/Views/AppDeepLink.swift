import Foundation
import SwiftUI
import ThinkTodoCore

/// 앱이 URL로 열릴 때 할 일.
/// - `thinktodo://add`: 오늘 탭으로 가서 빠른 메모를 연다. 잠금화면 위젯이 이 주소로 앱을 연다.
/// - `thinktodo://day/<yyyy-MM-dd>`: 그 날의 목록을 연다(달력 탭에서 그 날을 고르고 그 달을 보인다). 홈 화면 위젯이 쓴다.
enum AppDeepLink: Equatable {
  case add
  case day(CalendarDate)

  /// URL 주소 규칙(scheme 이름은 `project.yml`의 URL types와 같아야 한다).
  static let scheme = "thinktodo"

  /// scheme은 `thinktodo`이고 사용자·포트가 없어야 한다. 호스트·scheme 대소문자는 가리지 않는다. 다른 꼴은 nil이라 무시한다.
  /// - `add`: 경로가 없거나 `/`뿐. 질의(`?...`)와 조각(`#...`)은 쓰지 않으므로 있어도 받는다.
  /// - `day`: 경로가 `/`와 실제로 있는 날짜(`YYYY-MM-DD`) 하나뿐. 날짜 뒤의 경로, 질의, 조각이 붙으면 받지 않는다.
  init?(url: URL) {
    guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.scheme?.lowercased() == Self.scheme,
      parts.user == nil, parts.password == nil, parts.port == nil
    else { return nil }
    switch parts.host?.lowercased() {
    case "add" where parts.path.isEmpty || parts.path == "/":
      self = .add
    case "day" where parts.path.hasPrefix("/") && parts.query == nil && parts.fragment == nil:
      // `CalendarDate`가 고정 폭 `YYYY-MM-DD`와 달력에 있는 날짜만 받는다(끝의 `/`나 덧붙은 경로는 열 자리가 넘어 거른다).
      guard let date = CalendarDate(String(parts.path.dropFirst())) else { return nil }
      self = .day(date)
    default:
      return nil
    }
  }
}

extension EnvironmentValues {
  /// "빠른 메모를 열어 달라"는 요청. 딥링크가 켜고(맥은 앱 메뉴의 ⌘N도), 받는 쪽(`PhoneRoot`, `MacRoot`)이 받자마자 끄고(`AddRequest`) 오늘로 옮겨 빠른 메모를 연다.
  /// 오늘이 아닌 목록(달력의 고른 날)은 이 값을 받지 않는다.
  @Entry var addFocusRequest: Binding<Bool> = .constant(false)

  /// "이 날을 열어 달라"는 요청(`thinktodo://day/...`). 딥링크가 채우고, 받는 쪽(`PhoneRoot`, `MacRoot`)이 받자마자 비우고(`DayRequest`)
  /// 달력에서 그 날을 연다. 처음 뜰 때 이미 채워져 있어도 받는 쪽이 뜰 때 읽는다(앱이 꺼져 있다가 위젯으로 열린 경우).
  @Entry var dayRequest: Binding<CalendarDate?> = .constant(nil)

  /// 켜져 있는 동안 오늘 목록(`TodayBriefingList`)은 오류 알림을 미룬다(`PhoneRoot`·`MacRoot`가 빠른 메모 시트가 화면에 있는 동안 켠다).
  /// 시트가 직접 저장 실패 알림을 보이므로, 같은 오류를 목록이 시트 밑에서 또 띄우다 시트를 닫아 버리지 않게 한다.
  @Entry var defersErrorAlert: Bool = false
}
