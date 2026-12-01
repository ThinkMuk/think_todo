import Foundation
import Testing

@testable import ThinkTodo

/// `thinktodo://add`만 받고 나머지 주소는 무시하는지 고정한다.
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

  /// `project.yml`의 URL types와 같은 이름이어야 시스템이 이 앱으로 보내 준다.
  @Test func schemeNameMatchesProjectConfiguration() {
    #expect(AppDeepLink.scheme == "thinktodo")
  }
}
