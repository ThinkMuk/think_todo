import Foundation
import ThinkTodoCore

/// 위젯 대형에서 사용자가 달력에서 고른 날. 앱 그룹 `UserDefaults`에 날짜와 적은 시각을 적어 두고,
/// 적은 지 1시간이 지났거나 자정이 지나면 오늘로 돌아온다(설계 5절).
///
/// 이 파일은 Foundation과 ThinkTodoCore만 쓰는 순수 계산이라 앱 테스트 타깃도 같은 파일을 함께 컴파일해 테스트한다(`SelectedDayTests`).
/// 저장 위치(`SharedStoreLocation.userDefaults`)는 부르는 쪽이 넘긴다.
enum SelectedDay {
  /// 위젯이 읽는 저장된 값. 날짜와, 언제 골랐는지(만료 계산용).
  struct Stored: Equatable, Sendable {
    let day: CalendarDate
    let writtenAt: Date
  }

  /// 고른 날이 살아 있는 최대 시간(초).
  static let lifetime: TimeInterval = 60 * 60

  /// `UserDefaults` 키. 위젯이 쓰는 값이라 `widget.` 이름 공간에 둔다. 읽고 쓰는 곳은 이 둘뿐이다.
  static let dayKey = "widget.selectedDay"
  static let writtenAtKey = "widget.selectedDayWrittenAt"

  // MARK: - 저장

  /// 고른 날을 적는다(`yyyy-MM-dd` 문자열과 적은 시각). 나중에 적은 값이 이긴다.
  static func write(_ day: CalendarDate, at date: Date, to defaults: UserDefaults) {
    defaults.set(day.string, forKey: dayKey)
    defaults.set(date, forKey: writtenAtKey)
  }

  /// 적힌 값. 날짜가 없거나 없는 날짜이거나 적은 시각이 없으면 nil이다(언제 만료되는지 모르는 값은 쓰지 않는다).
  static func read(from defaults: UserDefaults) -> Stored? {
    guard let string = defaults.string(forKey: dayKey), let day = CalendarDate(string),
      let writtenAt = defaults.object(forKey: writtenAtKey) as? Date
    else { return nil }
    return Stored(day: day, writtenAt: writtenAt)
  }

  // MARK: - 만료

  /// 적은 지 1시간이 되는 때와 적은 날의 다음 자정 가운데 빠른 쪽. 그 순간부터 오늘로 돌아온다.
  static func expiry(of stored: Stored, calendar: Calendar = Calendar(identifier: .gregorian)) -> Date {
    min(
      stored.writtenAt.addingTimeInterval(lifetime),
      TodayTimeline.nextMidnight(after: stored.writtenAt, calendar: calendar))
  }

  /// `now`에 이 값이 아직 효력이 있는지: 적은 뒤 만료 전이고(만료 시각 그 순간은 만료), 오늘이 속한 달 안의 날이다.
  /// 적은 시각이 `now`보다 뒤면(시계를 되돌렸다) 낡은 값이 오래 남지 않게 만료로 본다.
  /// 달력은 이번 달만 그리므로 이번 달 밖의 날은 어떤 경우에도 보이지 않는다.
  static func isLive(
    _ stored: Stored, at now: Date, calendar: Calendar = Calendar(identifier: .gregorian)
  ) -> Bool {
    guard now >= stored.writtenAt, now < expiry(of: stored, calendar: calendar) else { return false }
    let today = CalendarDate.today(in: calendar.timeZone, now: now)
    return stored.day.year == today.year && stored.day.month == today.month
  }

  /// `now`에 위젯이 목록으로 보일 날: 살아 있는 고른 날, 아니면 오늘.
  static func effectiveDay(
    stored: Stored?, now: Date, calendar: Calendar = Calendar(identifier: .gregorian)
  ) -> CalendarDate {
    if let stored, isLive(stored, at: now, calendar: calendar) { return stored.day }
    return CalendarDate.today(in: calendar.timeZone, now: now)
  }
}
