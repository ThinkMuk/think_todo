import ThinkTodoCore

/// 미루기 날짜 고르기의 판정과 이동 규칙(설계 6.4). 화면 없이 검사하도록 순수 값으로 둔다.
struct PostponeDateRules: Equatable {
  /// 오늘. 이 날 앞은 고를 수 없다(미루기는 뒤로 보내는 일이다).
  let today: CalendarDate
  /// 원래 날짜(할 일이 지금 있는 날). 고를 수 없고 달력에 점선 원으로 보인다.
  let origin: CalendarDate

  /// 이 달 앞으로는 달을 넘기지 않는다(`MonthView.earliestMonth`). 달만 보므로 날은 상관없다.
  var earliestMonth: CalendarDate { today }

  /// 키보드로 고른 날을 옮기는 단위.
  enum Move: Equatable {
    /// ← →: 하루씩.
    case day(Int)
    /// ↑ ↓: 한 주씩.
    case week(Int)
    /// Page Up / Page Down: 한 달씩(같은 날짜, 그 달에 없으면 마지막 날).
    case month(Int)
    /// Home: 오늘.
    case today
  }

  /// 오늘 이후(오늘 포함)이고 원래 날짜가 아니며 계약의 연도 범위 안인 날만 고를 수 있다.
  func isSelectable(_ date: CalendarDate) -> Bool {
    date >= today && date != origin && date.isInContractRange
  }

  /// `date`에서 `move`만큼 옮긴 날. 옮길 수 없으면 `date` 그대로다.
  /// - 오늘 이전이나 계약 범위 밖으로는 가지 않는다(멈춤).
  /// - 원래 날짜에 닿으면 가던 방향으로 한 칸 더 간다(→ 다음 날, ← 전날, ↑↓ 한 주 더). 그 칸이 오늘 이전이면 멈춘다.
  ///   설계는 화살표만 말한다. Page Up/Down은 하루, Home(오늘이 원래 날짜일 때)은 다음 날로 같은 꼴을 따른다.
  func moved(_ date: CalendarDate, _ move: Move) -> CalendarDate {
    let target: CalendarDate
    let overshoot: Int
    switch move {
    case .day(let count):
      target = date.adding(days: count)
      overshoot = count
    case .week(let count):
      target = date.adding(days: count * 7)
      overshoot = count * 7
    case .month(let count):
      target = adding(months: count, to: date)
      overshoot = count < 0 ? -1 : 1
    case .today:
      target = today
      overshoot = 1
    }
    guard isInRange(target) else { return date }
    guard target == origin else { return target }
    let beyond = target.adding(days: overshoot)
    return isInRange(beyond) ? beyond : date
  }

  /// 오늘 이후이고 계약 범위 안인가(원래 날짜는 따지지 않는다).
  private func isInRange(_ date: CalendarDate) -> Bool {
    date >= today && date.isInContractRange
  }

  /// `months`개월 뒤(앞)의 같은 날짜. 그 달에 없으면 마지막 날. 계약 범위 밖의 연도가 되면 범위 밖 날짜를 돌려준다(`isInRange`가 거른다).
  private func adding(months: Int, to date: CalendarDate) -> CalendarDate {
    let index = date.year * 12 + (date.month - 1) + months
    let year = index / 12
    let month = index % 12 + 1
    let lastDay = CalendarDate(year: year, month: month + 1, day: 1).adding(days: -1).day
    return CalendarDate(year: year, month: month, day: min(date.day, lastDay))
  }
}
