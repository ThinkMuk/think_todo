#if os(macOS)
  import SwiftUI
  import Testing
  import ThinkTodoCore

  @testable import ThinkTodo

  /// 위 막대의 관리 모달(카테고리·루틴·설정)의 순수 판단: 크기와 제목, 아이콘 톤, 시트 하나 규칙, 목록↔편집 상태, 저장 가능 여부.
  @Suite struct MacModalTests {
    // MARK: 틀(3.1)

    @Test func eachModalHasItsDesignedSize() {
      #expect(MacModal.categories.width == 480)
      #expect(MacModal.routines.width == 520)
      #expect(MacModal.settings(focus: nil).width == 560)
      #expect(MacModal.height == 520)
      #expect(MacModal.headerHeight == 48)
    }

    @Test func headerTitlesAndAddLabels() {
      #expect(MacModal.categories.title == "카테고리")
      #expect(MacModal.routines.title == "루틴")
      #expect(MacModal.settings(focus: nil).title == "설정")
      #expect(MacModal.categories.addLabel == "카테고리 추가")
      #expect(MacModal.routines.addLabel == "루틴 추가")
      // 설정에는 추가 단추가 없다.
      #expect(MacModal.settings(focus: nil).addLabel == nil)
      #expect(MacModal.settings(focus: .jobs).addLabel == nil)
    }

    /// 내용 폭은 모달 폭에서 가로 패딩 20씩을 뺀 값이다(설정은 560 - 40 = 520).
    @Test func contentWidthIsTheModalWidthMinusSidePadding() {
      #expect(MacModal.sideInset == 20)
      #expect(MacModal.settings(focus: nil).contentWidth == 520)
      #expect(MacModal.categories.contentWidth == 440)
      #expect(MacModal.routines.contentWidth == 480)
    }

    /// 시트는 종류마다 하나다. 포커스 요청만 다른 설정은 같은 시트다.
    @Test func settingsFocusDoesNotChangeTheSheetIdentity() {
      #expect(MacModal.settings(focus: nil).id == MacModal.settings(focus: .jobs).id)
      #expect(MacModal.categories.id != MacModal.routines.id)
      #expect(MacModal.routines.id != MacModal.settings(focus: nil).id)
    }

    // MARK: 위 막대 아이콘 톤

    @Test func iconIsBrandOnlyWhileItsOwnModalIsOpen() {
      #expect(MacModal.iconTone(open: .categories, target: .categories) == .brand)
      #expect(MacModal.iconTone(open: .routines, target: .routines) == .brand)
      #expect(MacModal.iconTone(open: .categories, target: .routines) == .neutral)
      #expect(MacModal.iconTone(open: .routines, target: .settings(focus: nil)) == .neutral)
      #expect(MacModal.iconTone(open: nil, target: .categories) == .neutral)
    }

    /// 채용 칸의 "설정 열기"로 열린 설정(`focus: .jobs`)도 톱니를 밝힌다.
    @Test func gearLightsUpForSettingsOpenedWithAFocusRequest() {
      #expect(MacModal.iconTone(open: .settings(focus: .jobs), target: .settings(focus: nil)) == .brand)
      #expect(MacModal.iconTone(open: .settings(focus: nil), target: .settings(focus: nil)) == .brand)
      #expect(MacModal.iconTone(open: .settings(focus: .jobs), target: .categories) == .neutral)
    }

    // MARK: 시트는 하나만, 모달이 떠 있으면 날짜 키는 듣지 않는다

    @Test func sheetShownCoversQuickMemoAndEveryModal() {
      #expect(MacSheetGate.sheetShown(quickMemo: false, modal: nil) == false)
      #expect(MacSheetGate.sheetShown(quickMemo: true, modal: nil))
      #expect(MacSheetGate.sheetShown(quickMemo: false, modal: .categories))
      #expect(MacSheetGate.sheetShown(quickMemo: false, modal: .routines))
      #expect(MacSheetGate.sheetShown(quickMemo: false, modal: .settings(focus: .jobs)))
    }

    @Test func quickMemoAndManageModalNeverShowAtOnce() {
      #expect(MacSheetGate.canOpenQuickMemo(modal: nil))
      #expect(MacSheetGate.canOpenQuickMemo(modal: .categories) == false)
      #expect(MacSheetGate.canOpenQuickMemo(modal: .settings(focus: nil)) == false)
      #expect(MacSheetGate.canOpenModal(quickMemo: false, current: nil))
      #expect(MacSheetGate.canOpenModal(quickMemo: true, current: nil) == false)
      #expect(MacSheetGate.canOpenModal(quickMemo: false, current: .routines) == false)
    }

    /// 날짜 이동 키(⌘←/→, ⌥⌘←/→)는 모달이 떠 있는 동안 보드가 듣지 않는다. `sheetShown`에 넘기는 값으로 확인한다.
    @Test(arguments: [
      (BoardShortcut.leftArrowKeyCode, BoardShortcut.Modifiers([.command])),
      (BoardShortcut.rightArrowKeyCode, BoardShortcut.Modifiers([.command])),
      (BoardShortcut.leftArrowKeyCode, BoardShortcut.Modifiers([.command, .option])),
      (BoardShortcut.rightArrowKeyCode, BoardShortcut.Modifiers([.command, .option])),
    ])
    func dateKeysAreNotHeardWhileAModalIsUp(keyCode: UInt16, modifiers: BoardShortcut.Modifiers) {
      func action(modal: MacModal?, quickMemo: Bool) -> BoardShortcut? {
        BoardShortcut.action(
          keyCode: keyCode, modifiers: modifiers, isBoard: true, isEditingText: false,
          sheetShown: MacSheetGate.sheetShown(quickMemo: quickMemo, modal: modal))
      }
      #expect(action(modal: nil, quickMemo: false) != nil)
      #expect(action(modal: .categories, quickMemo: false) == nil)
      #expect(action(modal: .routines, quickMemo: false) == nil)
      #expect(action(modal: .settings(focus: nil), quickMemo: false) == nil)
      #expect(action(modal: nil, quickMemo: true) == nil)
    }

    /// 보이지 않는 ⌘T("오늘로")도 시트가 떠 있으면 꺼 둔다.
    @Test func todayShortcutFollowsTheSameGate() {
      #expect(MacSheetGate.allowsBoardShortcuts(quickMemo: false, modal: nil))
      #expect(MacSheetGate.allowsBoardShortcuts(quickMemo: true, modal: nil) == false)
      #expect(MacSheetGate.allowsBoardShortcuts(quickMemo: false, modal: .settings(focus: .jobs)) == false)
    }

    // MARK: 편집 화면 머리(3.2)

    @Test func editHeaderTexts() {
      #expect(MacModal.categories.backLabel == "카테고리")
      #expect(MacModal.routines.backLabel == "루틴")
      #expect(MacModal.categories.editTitle(isNew: true) == "카테고리 추가")
      #expect(MacModal.categories.editTitle(isNew: false) == "카테고리 편집")
      #expect(MacModal.routines.editTitle(isNew: true) == "루틴 추가")
      #expect(MacModal.routines.editTitle(isNew: false) == "루틴 편집")
      // 설정에는 편집 화면이 없다.
      #expect(MacModal.settings(focus: nil).backLabel == nil)
      #expect(MacModal.settings(focus: nil).editTitle(isNew: true) == nil)
    }

    @Test func saveIsOffForABlankName() {
      #expect(ManageEditRules.canSave(text: "") == false)
      #expect(ManageEditRules.canSave(text: "   ") == false)
      #expect(ManageEditRules.canSave(text: " \n ") == false)
      #expect(ManageEditRules.canSave(text: "운동"))
      #expect(ManageEditRules.canSave(text: " 운동 "))
    }

    // MARK: 목록↔편집 상태 하나

    private struct Row: Identifiable {
      let id: Int
    }

    @Test func flowStartsOnTheList() {
      let flow = ManageEditFlow<Row>()
      #expect(flow.isEditing == false)
      #expect(flow.editing == nil)
      #expect(flow.reveal == nil)
    }

    @Test func flowGoesToEditAndBackRevealingTheEditedRow() {
      var flow = ManageEditFlow<Row>()
      flow.edit(Row(id: 7))
      #expect(flow.isEditing)
      #expect(flow.editing?.id == 7)

      flow.finish()
      #expect(flow.isEditing == false)
      #expect(flow.reveal == 7)

      // 다른 줄을 고쳤다 돌아오면 그 줄을 보인다.
      flow.edit(Row(id: 3))
      flow.finish()
      #expect(flow.reveal == 3)
    }

    @Test func finishingWhileOnTheListKeepsTheLastRevealedRow() {
      var flow = ManageEditFlow<Row>()
      flow.edit(Row(id: 5))
      flow.finish()
      flow.finish()
      #expect(flow.reveal == 5)
      #expect(flow.isEditing == false)
    }

    // MARK: 포커스

    /// 새 항목은 빈 칸(커서를 옮길 것이 없다), 기존 항목은 커서가 글 끝이다.
    @Test func caretGoesToTheEndOnlyForExistingItems() {
      #expect(MacEditFocus.placesCaretAtEnd(isNew: true) == false)
      #expect(MacEditFocus.placesCaretAtEnd(isNew: false))
    }
  }
#endif
