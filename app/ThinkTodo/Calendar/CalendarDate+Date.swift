import Foundation
import ThinkTodoCore

/// 화면 부품(`DatePicker`, 한국어 날짜 글자)이 `Date`를 쓰므로 `CalendarDate`와 오가는 변환을 한곳에 둔다.
/// 계산은 모두 그레고리력과 현재 시간대로 한다(`CalendarDate.today()`와 같다).
extension CalendarDate {
  /// 그날 0시의 `Date`.
  var startOfDay: Date? {
    Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day))
  }

  init(_ date: Date) {
    let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
    self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
  }

  /// 앱은 한국어만 쓰므로 로캘을 고정한다(시스템 언어와 관계없이 "12월 1일 화요일" 꼴).
  func koreanText(_ format: Date.FormatStyle) -> String {
    guard let startOfDay else { return string }
    return startOfDay.formatted(format.locale(Locale(identifier: "ko_KR")))
  }
}
