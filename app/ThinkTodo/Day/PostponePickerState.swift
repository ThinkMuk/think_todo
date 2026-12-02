import Foundation
import ThinkTodoCore

/// 미루기 날짜 고르기(맥 팝오버)의 상태(설계 6.2·6.4): 고른 날, 빠른 선택, 두 번 누르기, 옮기기 요청, 안내 글자.
/// 화면 없이 검사하도록 순수 값으로 둔다. 날짜 판정과 이동 규칙은 `PostponeDateRules`가 맡는다.
/// 빠른 선택·고르기·키보드 이동은 고른 날만 바꾼다. 옮기는 일은 `requestMove()`를 부르는 쪽
/// ("옮기기" 단추, Return, 날짜 칸 두 번 누르기)만 시작한다.
struct PostponePickerState: Equatable {
  let rules: PostponeDateRules
  private let plan: PostponePlan
  /// 지금 고른 날. 항상 고를 수 있는 날이다.
  private(set) var selected: CalendarDate
  /// 옮기기를 이미 요청했는가. 요청한 뒤에는 아무것도 바뀌지 않는다(Return과 "옮기기"가 겹쳐도 한 번만 옮긴다).
  private(set) var isMoving = false
  /// 직전에 고른 날 칸 누름. 두 번 누름을 알아보는 데만 쓴다.
  private var lastTap: Tap?

  private struct Tap: Equatable {
    let date: CalendarDate
    let time: Date
  }

  /// 날짜 칸을 눌렀을 때의 결과.
  enum TapOutcome: Equatable {
    /// 고를 수 없는 날이거나 이미 옮기는 중이라 무시했다.
    case ignored
    /// 그 날을 골랐다(첫 번째 누름).
    case selected
    /// 같은 날을 이어서 눌렀다. 부르는 쪽이 `requestMove()`로 옮긴다.
    case move
  }

  init(todoDate: CalendarDate, today: CalendarDate) {
    let rules = PostponeDateRules(today: today, origin: todoDate)
    let plan = PostponePlan.make(todoDate: todoDate, today: today)
    self.rules = rules
    self.plan = plan
    // 처음 고를 날은 기존 날짜 고르기와 같은 `pickerDefault`다. 계약 범위 밖이면 고를 수 있는 가까운 날로 대신한다.
    selected =
      [plan.pickerDefault, today, today.adding(days: 1)].first(where: rules.isSelectable) ?? plan.pickerDefault
  }

  /// 달력 위에서 점선 원으로 보이는 원래 날짜.
  var origin: CalendarDate { rules.origin }

  /// 빠른 선택 셋.
  var shortcuts: [PostponePlan.Shortcut] { plan.shortcuts }

  func isSelectable(_ date: CalendarDate) -> Bool {
    rules.isSelectable(date)
  }

  /// 고른 날이 그 달에 있는가. 빠른 선택이나 키보드로 다른 달의 날을 고르면 보이는 달을 따라 옮기는 데 쓴다.
  func isSelectedVisible(year: Int, month: Int) -> Bool {
    selected.year == year && selected.month == month
  }

  /// `date`를 고른다. 고를 수 없는 날이거나 옮기는 중이면 아무것도 하지 않고 false.
  @discardableResult
  mutating func select(_ date: CalendarDate) -> Bool {
    guard !isMoving, isSelectable(date) else { return false }
    selected = date
    lastTap = nil
    return true
  }

  /// 키보드(← → ↑ ↓, Page Up/Down, Home)로 고른 날을 옮긴다.
  mutating func move(_ move: PostponeDateRules.Move) {
    guard !isMoving else { return }
    selected = rules.moved(selected, move)
    lastTap = nil
  }

  /// 빠른 선택을 고른 날로 삼는다. 옮기지는 않는다.
  mutating func choose(_ shortcut: PostponePlan.Shortcut) {
    select(shortcut.date)
  }

  /// 날짜 칸을 눌렀다. 같은 날을 `doubleClickInterval` 안에 다시 누르면 `.move`(두 번 누름).
  /// 고를 수 없는 날을 누르면 무시하고, 이어진 누름도 끊는다.
  mutating func tap(_ date: CalendarDate, at time: Date, doubleClickInterval: TimeInterval) -> TapOutcome {
    guard !isMoving, isSelectable(date) else {
      lastTap = nil
      return .ignored
    }
    if let lastTap, lastTap.date == date, time.timeIntervalSince(lastTap.time) <= doubleClickInterval {
      self.lastTap = nil
      selected = date
      return .move
    }
    selected = date
    lastTap = Tap(date: date, time: time)
    return .selected
  }

  /// 옮기기를 요청한다. 처음 부르면 고른 날을 돌려주고 그 뒤로는 nil이다(한 번만 옮긴다).
  mutating func requestMove() -> CalendarDate? {
    guard !isMoving else { return nil }
    isMoving = true
    return selected
  }

  /// "12월 5일 토요일에서".
  var originText: String {
    "\(Self.dayText(origin))에서"
  }

  /// "12월 6일 일요일로".
  var selectedText: String {
    "\(Self.dayText(selected))로"
  }

  private static func dayText(_ date: CalendarDate) -> String {
    date.koreanText(.dateTime.month().day().weekday(.wide))
  }
}
