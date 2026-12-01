import Testing

@testable import ThinkTodo

/// 빠른 메모를 어떤 규칙으로 닫을지: `+`는 이어 적기, 딥링크는 하나 적고 닫힘, 맥은 늘 이어 적기.
@Suite struct QuickMemoPresentationTests {
  @Test func addButtonStaysOpen() {
    #expect(QuickMemoPresentation.rule(opener: .addButton, current: nil, alwaysStaysOpen: false) == .staysOpen)
  }

  @Test func deepLinkClosesAfterAdd() {
    #expect(QuickMemoPresentation.rule(opener: .deepLink, current: nil, alwaysStaysOpen: false) == .closesAfterAdd)
  }

  @Test func deepLinkWhileOpenKeepsTheCurrentRule() {
    #expect(QuickMemoPresentation.rule(opener: .deepLink, current: .staysOpen, alwaysStaysOpen: false) == .staysOpen)
    #expect(
      QuickMemoPresentation.rule(opener: .addButton, current: .closesAfterAdd, alwaysStaysOpen: false)
        == .closesAfterAdd)
  }

  @Test func macAlwaysStaysOpen() {
    #expect(QuickMemoPresentation.rule(opener: .deepLink, current: nil, alwaysStaysOpen: true) == .staysOpen)
    #expect(
      QuickMemoPresentation.rule(opener: .deepLink, current: .closesAfterAdd, alwaysStaysOpen: true) == .staysOpen)
  }

  @Test func staysOpenNeverClosesAfterSubmit() {
    #expect(!QuickMemoPresentation.closesAfterSubmit(rule: .staysOpen, saved: true, isBlankAfterSave: true))
    #expect(!QuickMemoPresentation.closesAfterSubmit(rule: .staysOpen, saved: true, isBlankAfterSave: false))
    #expect(!QuickMemoPresentation.closesAfterSubmit(rule: .staysOpen, saved: false, isBlankAfterSave: false))
  }

  @Test func closesAfterAddClosesOnlyWhenSavedAndNothingIsLeft() {
    #expect(QuickMemoPresentation.closesAfterSubmit(rule: .closesAfterAdd, saved: true, isBlankAfterSave: true))
    // 저장하는 동안 더 적은 글이 남았으면 열어 둔다.
    #expect(!QuickMemoPresentation.closesAfterSubmit(rule: .closesAfterAdd, saved: true, isBlankAfterSave: false))
    // 저장에 실패하면 글을 남긴 채 열어 둔다.
    #expect(!QuickMemoPresentation.closesAfterSubmit(rule: .closesAfterAdd, saved: false, isBlankAfterSave: false))
  }
}
