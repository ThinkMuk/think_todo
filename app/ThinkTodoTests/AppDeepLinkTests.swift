import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// `thinktodo://add`와 `thinktodo://day/<날짜>`만 받고 나머지 주소는 무시하는지 고정한다.
@Suite struct AppDeepLinkTests {
  private func link(_ string: String) -> AppDeepLink? {
    URL(string: string).flatMap(AppDeepLink.init(url:))
  }

  @Test func addAddressIsAccepted() {
    #expect(link("thinktodo://add") == .add)
    // 끝의 `/`와 질의·조각은 받는다(경로가 비어 있는 것과 같다).
    #expect(link("thinktodo://add/") == .add)
    #expect(link("thinktodo://add?from=widget") == .add)
    #expect(link("thinktodo://add#top") == .add)
  }

  @Test func schemeAndHostIgnoreCase() {
    #expect(link("ThinkTodo://ADD") == .add)
  }

  @Test func otherHostsAreIgnored() {
    #expect(link("thinktodo://today") == nil)
    #expect(link("thinktodo://") == nil)
    #expect(link("thinktodo://addx") == nil)
    #expect(link("thinktodo://xadd") == nil)
    #expect(link("thinktodo:add") == nil)
  }

  @Test func otherPathsAreIgnored() {
    #expect(link("thinktodo://add/extra") == nil)
    #expect(link("thinktodo://add/../settings") == nil)
    #expect(link("thinktodo://add//") == nil)
  }

  @Test func otherSchemesAreIgnored() {
    #expect(link("https://add") == nil)
    #expect(link("otherapp://add") == nil)
    #expect(link("thinktodos://add") == nil)
  }

  @Test func userInfoAndPortAreIgnored() {
    #expect(link("thinktodo://user@add") == nil)
    #expect(link("thinktodo://user:pass@add") == nil)
    #expect(link("thinktodo://add:8080") == nil)
  }

  // MARK: - day

  private let dec4 = CalendarDate(year: 2026, month: 12, day: 4)

  @Test func dayAddressIsAccepted() {
    #expect(link("thinktodo://day/2026-12-04") == .day(dec4))
    #expect(link("thinktodo://day/2028-02-29") == .day(CalendarDate(year: 2028, month: 2, day: 29)))
    #expect(link("thinktodo://day/0001-01-01") == .day(CalendarDate(year: 1, month: 1, day: 1)))
    #expect(link("thinktodo://day/9999-12-31") == .day(CalendarDate(year: 9999, month: 12, day: 31)))
  }

  @Test func dayAddressIgnoresCaseOfSchemeAndHost() {
    #expect(link("ThinkTodo://DAY/2026-12-04") == .day(dec4))
  }

  /// 위젯이 `CalendarDate.string`으로 만든 주소가 그대로 돌아온다.
  @Test func dayAddressRoundTripsTheDateString() throws {
    let date = CalendarDate(year: 2026, month: 1, day: 9)
    #expect(link("thinktodo://day/\(date.string)") == .day(date))
  }

  @Test func dayAddressNeedsARealDate() {
    #expect(link("thinktodo://day/2026-02-30") == nil)
    #expect(link("thinktodo://day/2027-02-29") == nil)  // 평년
    #expect(link("thinktodo://day/2026-13-01") == nil)
    #expect(link("thinktodo://day/2026-00-10") == nil)
    #expect(link("thinktodo://day/2026-12-32") == nil)
    #expect(link("thinktodo://day/2026-12-00") == nil)
    #expect(link("thinktodo://day/0000-01-01") == nil)
  }

  @Test func dayAddressNeedsTheFixedDateFormat() {
    #expect(link("thinktodo://day") == nil)
    #expect(link("thinktodo://day/") == nil)
    #expect(link("thinktodo://day/2026-1-4") == nil)
    #expect(link("thinktodo://day/20261204") == nil)
    #expect(link("thinktodo://day/2026/12/04") == nil)
    #expect(link("thinktodo://day/2026-12-04x") == nil)
    #expect(link("thinktodo://day/+026-12-04") == nil)
    #expect(link("thinktodo://day/today") == nil)
  }

  @Test func dayAddressWithExtraPathIsIgnored() {
    #expect(link("thinktodo://day/2026-12-04/") == nil)
    #expect(link("thinktodo://day/2026-12-04/extra") == nil)
    #expect(link("thinktodo://day//2026-12-04") == nil)
    #expect(link("thinktodo://day/x/2026-12-04") == nil)
  }

  /// `add`는 질의·조각을 받지만 `day`는 날짜 말고는 아무것도 받지 않는다.
  @Test func dayAddressWithQueryOrFragmentIsIgnored() {
    #expect(link("thinktodo://day/2026-12-04?from=widget") == nil)
    #expect(link("thinktodo://day/2026-12-04?") == nil)
    #expect(link("thinktodo://day/2026-12-04#top") == nil)
    #expect(link("thinktodo://day/2026-12-04#") == nil)
  }

  @Test func dayAddressWithOtherHostSchemeUserOrPortIsIgnored() {
    #expect(link("thinktodo://days/2026-12-04") == nil)
    #expect(link("thinktodo://xday/2026-12-04") == nil)
    #expect(link("thinktodo:day/2026-12-04") == nil)
    #expect(link("thinktodo:///2026-12-04") == nil)
    #expect(link("https://day/2026-12-04") == nil)
    #expect(link("thinktodos://day/2026-12-04") == nil)
    #expect(link("thinktodo://user@day/2026-12-04") == nil)
    #expect(link("thinktodo://user:pass@day/2026-12-04") == nil)
    #expect(link("thinktodo://day:8080/2026-12-04") == nil)
  }

  /// 날짜는 `add`에 붙지 않고, `day`는 날짜 없이 열리지 않는다(두 주소가 서로의 규칙을 넘보지 않는다).
  @Test func addAndDayDoNotBorrowEachOthersForm() {
    #expect(link("thinktodo://add/2026-12-04") == nil)
    #expect(link("thinktodo://add") == .add)
  }

  /// `project.yml`의 URL types와 같은 이름이어야 시스템이 이 앱으로 보내 준다.
  @Test func schemeNameMatchesProjectConfiguration() {
    #expect(AppDeepLink.scheme == "thinktodo")
  }
}
