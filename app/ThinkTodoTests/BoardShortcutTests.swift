import Testing

@testable import ThinkTodo

@Suite struct BoardShortcutTests {
  private let left = BoardShortcut.leftArrowKeyCode
  private let right = BoardShortcut.rightArrowKeyCode

  private func action(
    _ keyCode: UInt16, _ modifiers: BoardShortcut.Modifiers, isBoard: Bool = true, isEditingText: Bool = false,
    sheetShown: Bool = false
  ) -> BoardShortcut? {
    BoardShortcut.action(
      keyCode: keyCode, modifiers: modifiers, isBoard: isBoard, isEditingText: isEditingText, sheetShown: sheetShown)
  }

  @Test func commandArrowsMoveOneDay() {
    #expect(action(left, .command) == .previousDay)
    #expect(action(right, .command) == .nextDay)
  }

  @Test func optionCommandArrowsMoveOneWeek() {
    #expect(action(left, [.command, .option]) == .previousWeek)
    #expect(action(right, [.command, .option]) == .nextWeek)
  }

  /// ⇧⌘←는 글 칸에서 줄 처음까지 선택을 넓히는 키라서, 다른 수식키가 하나라도 더 있으면 건드리지 않는다.
  @Test func extraModifiersAreNotHandled() {
    #expect(action(left, [.command, .shift]) == nil)
    #expect(action(right, [.command, .shift]) == nil)
    #expect(action(left, [.command, .control]) == nil)
    #expect(action(left, [.command, .option, .shift]) == nil)
  }

  @Test func arrowsWithoutCommandAreNotHandled() {
    #expect(action(left, []) == nil)
    #expect(action(right, .option) == nil)
    #expect(action(left, .shift) == nil)
    #expect(action(right, .control) == nil)
  }

  @Test func otherKeysAreNotHandled() {
    let tKeyCode: UInt16 = 17
    let upArrowKeyCode: UInt16 = 126
    #expect(action(tKeyCode, .command) == nil)
    #expect(action(upArrowKeyCode, .command) == nil)
  }

  @Test func managementScreensDoNotHandleKeys() {
    #expect(action(left, .command, isBoard: false) == nil)
    #expect(action(right, .command, isBoard: false) == nil)
    #expect(action(left, [.command, .option], isBoard: false) == nil)
    #expect(action(right, [.command, .option], isBoard: false) == nil)
  }

  /// 글을 적는 중에는 키가 글 칸으로 가서 줄 처음/끝 이동이 된다.
  @Test func editingTextLeavesTheKeysToTheTextField() {
    #expect(action(left, .command, isEditingText: true) == nil)
    #expect(action(right, .command, isEditingText: true) == nil)
    #expect(action(left, [.command, .option], isEditingText: true) == nil)
    #expect(action(right, [.command, .option], isEditingText: true) == nil)
  }

  @Test func aSheetOnScreenKeepsTheBoardStill() {
    #expect(action(left, .command, sheetShown: true) == nil)
    #expect(action(right, [.command, .option], sheetShown: true) == nil)
  }

  @Test func dayOffsets() {
    #expect(BoardShortcut.previousDay.dayOffset == -1)
    #expect(BoardShortcut.nextDay.dayOffset == 1)
    #expect(BoardShortcut.previousWeek.dayOffset == -7)
    #expect(BoardShortcut.nextWeek.dayOffset == 7)
  }
}
