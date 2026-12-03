import Foundation
import ThinkTodoCore

/// 맥 오늘 칸 머리의 제목과 부제를 화면 없이 만든다.
enum TodayColumnText {
  /// 오늘이면 "오늘", 다른 날이면 날짜 글("12월 4일 금요일").
  static func title(date: CalendarDate, today: CalendarDate) -> String {
    date == today ? "오늘" : fullDay(date)
  }

  /// 날짜 제목 옆 단추의 글. 오늘을 보는 중이면 "오늘"(눌리지 않는다), 다른 날이면 "오늘로".
  /// 다른 날의 제목 옆에 "오늘"만 있으면 그 날짜가 오늘이라는 표시로 읽힌다.
  static func returnButtonTitle(date: CalendarDate, today: CalendarDate) -> String {
    date == today ? "오늘" : "오늘로"
  }

  /// 앞부분과 개수를 " · "로 잇는다: 오늘은 "12월 2일 수요일 · 2 / 9", 어제·그제·내일·모레는 "모레 · 1 / 4", 그 밖의 날은 "1 / 4".
  /// 할 일이 없으면 개수 자리에 "할 일 없음"을 쓴다(말이 없는 먼 날도 부제가 비지 않는다).
  static func subtitle(date: CalendarDate, today: CalendarDate, done: Int, total: Int) -> String {
    let count = total > 0 ? "\(done) / \(total)" : "할 일 없음"
    guard let lead = lead(date: date, today: today) else { return count }
    return "\(lead) · \(count)"
  }

  /// 날짜를 막 바꿔 아직 읽는 중일 때의 부제. 개수 대신 "불러오는 중"을 쓴다("할 일 없음"으로 잘못 읽히지 않게).
  static func loadingSubtitle(date: CalendarDate, today: CalendarDate) -> String {
    guard let lead = lead(date: date, today: today) else { return "불러오는 중" }
    return "\(lead) · 불러오는 중"
  }

  /// 부제의 앞부분. 오늘은 날짜 글, 이틀 안은 말, 그 밖은 없음.
  private static func lead(date: CalendarDate, today: CalendarDate) -> String? {
    if date == today { return fullDay(date) }
    let words = [(-2, "그제"), (-1, "어제"), (1, "내일"), (2, "모레")]
    return words.first { date == today.adding(days: $0.0) }?.1
  }

  private static func fullDay(_ date: CalendarDate) -> String {
    date.koreanText(.dateTime.month().day().weekday(.wide))
  }
}
