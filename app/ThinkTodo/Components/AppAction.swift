/// 글자 대신 아이콘으로 보일 동작. `title`은 글자로 보일 때의 문구, `accessibilityLabel`은 아이콘만 보일 때 읽을 문구.
enum AppAction: CaseIterable {
  /// 순서 편집 시작.
  case reorder
  /// 순서 편집 마치기.
  case reorderDone
  /// 루틴 후보를 오늘 할 일에 넣기.
  case routineAdd
  /// 루틴 후보를 오늘은 건너뛰기.
  case routineSkip
  /// 지난 날짜의 할 일을 오늘로 옮기기.
  case postponeToday
  /// 내일로 미루기.
  case postponeTomorrow
  /// 날짜를 골라 미루기.
  case postponePick
  case delete
  /// 할 일 추가.
  case add
  case close

  var symbolName: String {
    switch self {
    case .reorder: "arrow.up.arrow.down"
    case .reorderDone: "checkmark"
    case .routineAdd: "plus"
    case .routineSkip: "moon.zzz"
    case .postponeToday: "arrow.uturn.down"
    case .postponeTomorrow: "arrow.turn.up.right"
    case .postponePick: "calendar.badge.clock"
    case .delete: "trash"
    case .add: "plus"
    case .close: "xmark"
    }
  }

  var title: String {
    switch self {
    case .reorder: "편집"
    case .reorderDone: "완료"
    case .routineAdd: "추가"
    case .routineSkip: "오늘은 쉬기"
    case .postponeToday: "오늘로"
    case .postponeTomorrow: "내일로"
    case .postponePick: "미루기"
    case .delete: "삭제"
    case .add: "추가"
    case .close: "닫기"
    }
  }

  /// 버튼에 글자를 함께 보이는 동작인가. 아니면 아이콘만 보이고 `accessibilityLabel`로 읽는다.
  var showsTitle: Bool {
    switch self {
    case .reorder, .reorderDone, .postponePick: true
    case .routineAdd, .routineSkip, .postponeToday, .postponeTomorrow, .delete, .add, .close: false
    }
  }

  var accessibilityLabel: String {
    switch self {
    case .reorder: "순서 편집"
    case .reorderDone: "순서 편집 마치기"
    case .routineAdd: "오늘 할 일에 추가"
    case .routineSkip: "오늘은 쉬기"
    case .postponeToday: "오늘로 옮기기"
    case .postponeTomorrow: "내일로 미루기"
    case .postponePick: "날짜 골라 미루기"
    case .delete: "삭제"
    case .add: "할 일 추가"
    case .close: "닫기"
    }
  }
}
