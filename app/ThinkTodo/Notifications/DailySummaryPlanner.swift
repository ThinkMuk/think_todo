import Foundation
import ThinkTodoCore

/// 걸어 둘 알림 하나. 날짜와 시각, 본문만 안다(시스템 알림 센터는 모른다).
struct PlannedNotification: Equatable, Sendable {
  let date: CalendarDate
  let hour: Int
  let minute: Int
  let body: String

  /// 날짜에서 정해지는 식별자. 같은 날 알림을 다시 걸면 이전 것을 덮는다.
  var identifier: String { DailySummaryPlanner.identifier(for: date) }

  /// 알림 센터 트리거에 넘기는 값: 연, 월, 일, 시, 분(그레고리력). 시간대는 비워 둬서 발화 시점의 기기 시간대를 따른다.
  var triggerComponents: DateComponents {
    var components = DateComponents()
    components.calendar = Calendar(identifier: .gregorian)
    components.year = date.year
    components.month = date.month
    components.day = date.day
    components.hour = hour
    components.minute = minute
    return components
  }

  /// 이 알림이 울릴 시각. `calendar`의 시간대로 읽는다.
  func fireDate(calendar: Calendar) -> Date? {
    calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day, hour: hour, minute: minute))
  }
}

/// 앞으로 며칠의 "오늘 할 일" 알림을 계획한다. 날짜만 다루고, 이미 지난 시각을 거르는 일은 스케줄러가 한다.
enum DailySummaryPlanner {
  /// 이 앱이 거는 알림의 식별자 접두사. 다시 걸 때 이 접두사가 붙은 것만 지운다.
  static let identifierPrefix = "daily-summary-"

  static func identifier(for date: CalendarDate) -> String {
    identifierPrefix + date.string
  }

  /// `today`부터 `days`일 동안, 남은 할 일이 있는 날마다 알림 하나.
  ///
  /// - `summaries`: 날짜별 (완료, 전체) 개수(후보 제외). 남은 개수는 전체 - 완료이고, 요약이 없는 날은 알리지 않는다.
  /// - `titles`: 날짜별로 남은(끝내지 않은) 할 일 제목을 화면 순서로. 앞의 둘만 이름을 댄다.
  ///
  /// 본문: `오늘 할 일 3개: 빨래, 청소 외 1개`. 남은 것이 둘 이하면 `외`를 붙이지 않는다.
  static func plan(
    from today: CalendarDate, days: Int = 7, time: (hour: Int, minute: Int),
    summaries: [CalendarDate: (done: Int, total: Int)], titles: [CalendarDate: [String]]
  ) -> [PlannedNotification] {
    (0..<max(days, 0)).compactMap { offset in
      let date = today.adding(days: offset)
      guard let summary = summaries[date] else { return nil }
      let remaining = summary.total - summary.done
      guard remaining > 0 else { return nil }
      return PlannedNotification(
        date: date, hour: time.hour, minute: time.minute,
        body: body(remaining: remaining, titles: titles[date] ?? []))
    }
  }

  private static func body(remaining: Int, titles: [String]) -> String {
    let named = Array(titles.prefix(min(2, remaining)))
    guard !named.isEmpty else { return "오늘 할 일 \(remaining)개" }
    var body = "오늘 할 일 \(remaining)개: " + named.joined(separator: ", ")
    if remaining > named.count { body += " 외 \(remaining - named.count)개" }
    return body
  }
}
