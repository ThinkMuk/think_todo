import ThinkTodoCore

/// 주간 보드가 보이는 한 주의 날짜 계산.
enum WeekRange {
  /// `date`가 든 주의 7일. `start` 요일부터 이어진다.
  static func containing(_ date: CalendarDate, start: WeekStart = .sunday) -> [CalendarDate] {
    // isoWeekday는 월=1 … 일=7이다. 시작 요일에서 며칠 지났는지: 일요일 시작이면 일=0 … 토=6, 월요일 시작이면 월=0 … 일=6.
    let elapsed =
      switch start {
      case .sunday: date.isoWeekday % 7
      case .monday: date.isoWeekday - 1
      }
    let first = date.adding(days: -elapsed)
    return (0..<7).map { first.adding(days: $0) }
  }

  /// 요일 머리글 일곱 개를 `start` 요일부터 늘어놓은 것(일요일 시작이면 "일"…"토").
  static func weekdayNames(start: WeekStart = .sunday) -> [String] {
    let sundayFirst = ["일", "월", "화", "수", "목", "금", "토"]
    switch start {
    case .sunday: return sundayFirst
    case .monday: return Array(sundayFirst.dropFirst()) + [sundayFirst[0]]
    }
  }

  /// "11월 29일 - 12월 5일". 첫날과 끝날의 해가 다르면 해를 붙인다: "2026년 12월 27일 - 2027년 1월 2일".
  /// 한 달 안의 주도 양쪽에 달을 적는다("12월 6일 - 12월 12일").
  static func title(_ days: [CalendarDate]) -> String {
    guard let first = days.first, let last = days.last else { return "" }
    if first.year != last.year {
      return "\(first.year)년 \(first.month)월 \(first.day)일 - \(last.year)년 \(last.month)월 \(last.day)일"
    }
    return "\(first.month)월 \(first.day)일 - \(last.month)월 \(last.day)일"
  }
}
