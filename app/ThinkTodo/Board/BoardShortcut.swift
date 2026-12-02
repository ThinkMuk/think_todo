/// 맥 보드의 날짜 이동 키(⌘← → 하루, ⌥⌘← → 한 주)를 보드가 처리할지 정하는 순수 판단.
/// 키 이벤트를 받는 쪽(`BoardKeyMonitor`)이 상황을 읽어 넘기고, 여기서는 처리할 동작이나 nil(건드리지 않음)만 돌려준다.
enum BoardShortcut: Equatable {
  case previousDay
  case nextDay
  case previousWeek
  case nextWeek

  /// 키 이벤트의 수식키 중 판단에 쓰는 네 가지(화살표 키가 함께 싣는 `numericPad`, `function` 같은 것은 받는 쪽이 뺀다).
  struct Modifiers: OptionSet, Sendable {
    let rawValue: Int
    static let command = Modifiers(rawValue: 1 << 0)
    static let option = Modifiers(rawValue: 1 << 1)
    static let shift = Modifiers(rawValue: 1 << 2)
    static let control = Modifiers(rawValue: 1 << 3)
  }

  /// 가상 키 코드(`kVK_LeftArrow`, `kVK_RightArrow`). Carbon을 들이지 않으려고 값만 적는다.
  static let leftArrowKeyCode: UInt16 = 123
  static let rightArrowKeyCode: UInt16 = 124

  /// 이 동작이 고른 날을 옮기는 날 수.
  var dayOffset: Int {
    switch self {
    case .previousDay: -1
    case .nextDay: 1
    case .previousWeek: -7
    case .nextWeek: 7
    }
  }

  /// 키를 보드가 처리하면 동작을, 아니면 nil(이벤트를 그대로 흘려 보낸다).
  /// 보드 화면이 아니거나(관리 화면), 글을 적는 중이거나(⌘←/→는 글 칸의 줄 처음/끝 이동이다), 시트가 떠 있으면 처리하지 않는다.
  /// 수식키는 정확히 일치할 때만 본다(⇧⌘←는 글 선택이다).
  static func action(
    keyCode: UInt16, modifiers: Modifiers, isBoard: Bool, isEditingText: Bool, sheetShown: Bool
  ) -> BoardShortcut? {
    guard isBoard, !isEditingText, !sheetShown else { return nil }
    switch (keyCode, modifiers) {
    case (leftArrowKeyCode, [.command]): return .previousDay
    case (rightArrowKeyCode, [.command]): return .nextDay
    case (leftArrowKeyCode, [.command, .option]): return .previousWeek
    case (rightArrowKeyCode, [.command, .option]): return .nextWeek
    default: return nil
    }
  }
}
