import Testing

@testable import ThinkTodo

/// 빠른 메모 시트가 적던 글을 다루는 판단(끌어 닫기 막음, 닫힐 때 저장, 저장 뒤 비움)을 고정한다.
@Suite struct QuickMemoDraftTests {
  // MARK: - 비었는지

  @Test func blankMeansEmptyOrOnlyWhitespaceAndNewlines() {
    #expect(QuickMemoDraft.isBlank(""))
    #expect(QuickMemoDraft.isBlank("   "))
    #expect(QuickMemoDraft.isBlank(" \n\t "))
    #expect(!QuickMemoDraft.isBlank("우유"))
    #expect(!QuickMemoDraft.isBlank("  우유  "))
  }

  // MARK: - 끌어 닫기

  @Test func dragDismissIsBlockedOnlyWhileThereIsATextOrASaveInFlight() {
    #expect(QuickMemoDraft.blocksInteractiveDismiss(text: "우유", isSaving: false))
    #expect(QuickMemoDraft.blocksInteractiveDismiss(text: "", isSaving: true))
    #expect(!QuickMemoDraft.blocksInteractiveDismiss(text: "", isSaving: false))
    // 공백뿐인 글은 잃을 것이 없다.
    #expect(!QuickMemoDraft.blocksInteractiveDismiss(text: "  \n", isSaving: false))
  }

  // MARK: - 사라질 때 저장

  @Test func savesOnDisappearOnlyWhenThereIsATextNotAlreadyBeingSaved() {
    #expect(QuickMemoDraft.shouldSaveOnDisappear(text: "우유", isSaving: false))
    // 저장 중이면 같은 글을 또 넣지 않는다.
    #expect(!QuickMemoDraft.shouldSaveOnDisappear(text: "우유", isSaving: true))
    #expect(!QuickMemoDraft.shouldSaveOnDisappear(text: "", isSaving: false))
    #expect(!QuickMemoDraft.shouldSaveOnDisappear(text: "  ", isSaving: false))
  }

  // MARK: - 저장 성공 뒤 입력

  @Test func clearsTheFieldWhenTheTextIsUnchangedAfterSaving() {
    #expect(QuickMemoDraft.textAfterSuccessfulSave(saved: "우유", current: "우유") == "")
  }

  @Test func treatsDifferenceInOuterWhitespaceAsTheSameText() {
    // 저장은 앞뒤 공백을 빼고 하므로, 저장하는 동안 공백만 더해졌다면 같은 글이다.
    #expect(QuickMemoDraft.textAfterSuccessfulSave(saved: "우유", current: "우유 ") == "")
    #expect(QuickMemoDraft.textAfterSuccessfulSave(saved: " 우유\n", current: "우유") == "")
  }

  @Test func keepsTextTypedWhileSaving() {
    #expect(QuickMemoDraft.textAfterSuccessfulSave(saved: "우유", current: "우유 사기") == "우유 사기")
    #expect(QuickMemoDraft.textAfterSuccessfulSave(saved: "우유", current: "빵") == "빵")
  }

  @Test func staysEmptyWhenTheFieldWasClearedWhileSaving() {
    #expect(QuickMemoDraft.textAfterSuccessfulSave(saved: "우유", current: "") == "")
  }
}
