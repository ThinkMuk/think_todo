import Foundation

/// 달력 날짜(`YYYY-MM-DD`). 시각이나 시간대를 갖지 않는다.
/// 날짜 계산은 시스템 Calendar를 쓰지 않고 그레고리력 산술로만 한다(기기의 달력 설정에 영향받지 않는다).
public struct CalendarDate: Hashable, Comparable, Codable, Sendable {
  public let year: Int
  public let month: Int
  public let day: Int

  /// 범위를 벗어난 값은 그레고리력 기준으로 이월한다(예: 2026-02-30 → 2026-03-02).
  /// 연도는 검사하지 않는다. 계약의 연도 범위(0001~9999)는 `isInContractRange`로 확인하고,
  /// `TodoService`가 입구에서 거절한다.
  public init(year: Int, month: Int, day: Int) {
    if CivilCalendar.isRealDate(year: year, month: month, day: day) {
      self.init(validYear: year, month: month, day: day)
    } else {
      let monthIndex = month - 1
      let normalizedYear = year + CivilCalendar.floorDiv(monthIndex, 12)
      let normalizedMonth = CivilCalendar.floorMod(monthIndex, 12) + 1
      self.init(daysSinceEpoch: CivilCalendar.daysFromCivil(year: normalizedYear, month: normalizedMonth, day: 1) + day - 1)
    }
  }

  /// `YYYY-MM-DD` 형식만 받는다. 존재하지 않는 날짜(2026-02-30), 연도 0000, 다른 형식은 nil.
  public init?(_ string: String) {
    let bytes = Array(string.utf8)
    guard bytes.count == 10, bytes[4] == 0x2D, bytes[7] == 0x2D,
      let year = CivilCalendar.digits(bytes, 0..<4),
      let month = CivilCalendar.digits(bytes, 5..<7),
      let day = CivilCalendar.digits(bytes, 8..<10),
      CivilCalendar.isValid(year: year, month: month, day: day)
    else { return nil }
    self.init(validYear: year, month: month, day: day)
  }

  private init(validYear year: Int, month: Int, day: Int) {
    self.year = year
    self.month = month
    self.day = day
  }

  private init(daysSinceEpoch days: Int) {
    let civil = CivilCalendar.civilFromDays(days)
    self.init(validYear: civil.year, month: civil.month, day: civil.day)
  }

  public var string: String {
    CivilCalendar.pad(year, 4) + "-" + CivilCalendar.pad(month, 2) + "-" + CivilCalendar.pad(day, 2)
  }

  /// 계약 1장의 연도 범위(0001~9999) 안인지. `adding(days:)`와 `init(year:month:day:)`는 범위를 지키지 않으므로
  /// (연도 10240도 만들어진다) 값을 저장소에 넣기 전에 이것으로 확인한다.
  public var isInContractRange: Bool {
    (1...9999).contains(year)
  }

  public func adding(days: Int) -> CalendarDate {
    CalendarDate(daysSinceEpoch: daysSinceEpoch + days)
  }

  /// ISO-8601 요일. 1=월 … 7=일.
  public var isoWeekday: Int {
    // 1970-01-01은 목요일(4)
    CivilCalendar.floorMod(daysSinceEpoch + 3, 7) + 1
  }

  /// 시간대 안에서의 오늘 날짜. 그 시간대의 벽시계 날짜를 그대로 쓴다.
  public static func today(in timeZone: TimeZone = .current, now: Date = .now) -> CalendarDate {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let parts = calendar.dateComponents([.year, .month, .day], from: now)
    return CalendarDate(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
  }

  public static func < (lhs: CalendarDate, rhs: CalendarDate) -> Bool {
    (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let string = try container.decode(String.self)
    guard let date = CalendarDate(string) else {
      throw DecodingError.dataCorruptedError(
        in: container, debugDescription: "달력 날짜는 YYYY-MM-DD 형식이어야 한다: \(string)")
    }
    self = date
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(string)
  }

  var daysSinceEpoch: Int {
    CivilCalendar.daysFromCivil(year: year, month: month, day: day)
  }
}

/// 그레고리력 산술(Howard Hinnant의 civil-days 알고리즘). 시간대와 Calendar에 의존하지 않는다.
enum CivilCalendar {
  static func floorDiv(_ a: Int, _ b: Int) -> Int {
    let quotient = a / b
    return (a % b != 0 && (a < 0) != (b < 0)) ? quotient - 1 : quotient
  }

  static func floorMod(_ a: Int, _ b: Int) -> Int {
    a - floorDiv(a, b) * b
  }

  static func isLeap(_ year: Int) -> Bool {
    (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
  }

  static func daysInMonth(year: Int, month: Int) -> Int {
    switch month {
    case 2: isLeap(year) ? 29 : 28
    case 4, 6, 9, 11: 30
    default: 31
    }
  }

  /// 달력에 있는 날짜인지(연도는 보지 않는다).
  static func isRealDate(year: Int, month: Int, day: Int) -> Bool {
    (1...12).contains(month) && (1...daysInMonth(year: year, month: month)).contains(day)
  }

  /// 달력에 있고 계약의 연도 범위(0001~9999) 안인지. 문자열을 파싱할 때 쓴다.
  static func isValid(year: Int, month: Int, day: Int) -> Bool {
    (1...9999).contains(year) && isRealDate(year: year, month: month, day: day)
  }

  /// 1970-01-01을 0으로 하는 일 수.
  static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
    let y = month <= 2 ? year - 1 : year
    let era = floorDiv(y, 400)
    let yearOfEra = y - era * 400
    let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
    let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
    return era * 146_097 + dayOfEra - 719_468
  }

  static func civilFromDays(_ days: Int) -> (year: Int, month: Int, day: Int) {
    let z = days + 719_468
    let era = floorDiv(z, 146_097)
    let dayOfEra = z - era * 146_097
    let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
    let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
    let monthIndex = (5 * dayOfYear + 2) / 153
    let day = dayOfYear - (153 * monthIndex + 2) / 5 + 1
    let month = monthIndex < 10 ? monthIndex + 3 : monthIndex - 9
    let year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0)
    return (year, month, day)
  }

  /// ASCII 숫자만 허용하는 고정 폭 정수 파싱. 부호·공백·전각 숫자는 nil.
  static func digits(_ bytes: [UInt8], _ range: Range<Int>) -> Int? {
    var value = 0
    for index in range {
      let byte = bytes[index]
      guard byte >= 0x30, byte <= 0x39 else { return nil }
      value = value * 10 + Int(byte - 0x30)
    }
    return value
  }

  static func pad(_ value: Int, _ width: Int) -> String {
    let text = String(value)
    return String(repeating: "0", count: max(0, width - text.count)) + text
  }
}
