import Foundation

/// 계약 1장의 값 형식(시각, UUID, null 키)을 지키는 JSON 인코더/디코더.
public enum ContractCoding {
  public static func encoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    encoder.dateEncodingStrategy = .custom { date, encoder in
      guard let string = formatInstant(date) else {
        throw EncodingError.invalidValue(
          date,
          EncodingError.Context(
            codingPath: encoder.codingPath, debugDescription: "0001-01-01 ~ 9999-12-31 범위를 벗어난 시각이다"))
      }
      var container = encoder.singleValueContainer()
      try container.encode(string)
    }
    return encoder
  }

  /// 시각은 `YYYY-MM-DDTHH:mm:ss.SSSZ`(UTC, 밀리초 3자리)만 받는다.
  public static func decoder() -> JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      let container = try decoder.singleValueContainer()
      let string = try container.decode(String.self)
      guard let date = parseInstant(string) else {
        throw DecodingError.dataCorruptedError(
          in: container, debugDescription: "시각은 YYYY-MM-DDTHH:mm:ss.SSSZ 형식이어야 한다: \(string)")
      }
      return date
    }
    return decoder
  }

  /// 밀리초 미만을 버린다. `updatedAt`은 이 값으로 저장한다.
  public static func truncatedToMillis(_ date: Date) -> Date {
    guard let millis = epochMillis(date) else { return date }
    return Date(timeIntervalSince1970: Double(millis) / 1000)
  }

  // MARK: - 시각 <-> 문자열 (정수 밀리초로만 계산한다)

  // Date는 Double이라 `.349`가 `.348999…`로 저장될 수 있다. 이 오차(1µs 미만)를 흡수하려고
  // 밀리초 경계에 1µs 여유를 두고 내린다. Date의 해상도(현재 시각 근처에서 약 0.24µs)보다 크다.
  private static let boundarySlackMillis = 0.001
  private static let minMillis = -62_135_596_800_000  // 0001-01-01T00:00:00.000Z
  private static let maxMillis = 253_402_300_799_999  // 9999-12-31T23:59:59.999Z

  private static func epochMillis(_ date: Date) -> Int? {
    let scaled = date.timeIntervalSince1970 * 1000 + boundarySlackMillis
    guard scaled.isFinite else { return nil }
    let floored = scaled.rounded(.down)
    guard floored >= Double(minMillis), floored <= Double(maxMillis) else { return nil }
    return Int(floored)
  }

  /// 인코더가 문자열로 낼 수 있는 시각인지(연도 0001~9999, 유한한 값). `TodoService`가 저장 전에 확인한다.
  static func isInContractRange(_ date: Date) -> Bool {
    epochMillis(date) != nil
  }

  static func formatInstant(_ date: Date) -> String? {
    guard let millis = epochMillis(date) else { return nil }
    let seconds = CivilCalendar.floorDiv(millis, 1000)
    let days = CivilCalendar.floorDiv(seconds, 86_400)
    let secondOfDay = seconds - days * 86_400
    let civil = CivilCalendar.civilFromDays(days)
    let pad = CivilCalendar.pad
    return pad(civil.year, 4) + "-" + pad(civil.month, 2) + "-" + pad(civil.day, 2)
      + "T" + pad(secondOfDay / 3600, 2) + ":" + pad(secondOfDay % 3600 / 60, 2) + ":" + pad(secondOfDay % 60, 2)
      + "." + pad(millis - seconds * 1000, 3) + "Z"
  }

  static func parseInstant(_ string: String) -> Date? {
    let bytes = Array(string.utf8)
    guard bytes.count == 24,
      bytes[4] == 0x2D, bytes[7] == 0x2D, bytes[10] == 0x54,  // - - T
      bytes[13] == 0x3A, bytes[16] == 0x3A, bytes[19] == 0x2E, bytes[23] == 0x5A,  // : : . Z
      let year = CivilCalendar.digits(bytes, 0..<4),
      let month = CivilCalendar.digits(bytes, 5..<7),
      let day = CivilCalendar.digits(bytes, 8..<10),
      let hour = CivilCalendar.digits(bytes, 11..<13),
      let minute = CivilCalendar.digits(bytes, 14..<16),
      let second = CivilCalendar.digits(bytes, 17..<19),
      let milli = CivilCalendar.digits(bytes, 20..<23),
      CivilCalendar.isValid(year: year, month: month, day: day),
      hour < 24, minute < 60, second < 60
    else { return nil }
    let days = CivilCalendar.daysFromCivil(year: year, month: month, day: day)
    let seconds = days * 86_400 + hour * 3600 + minute * 60 + second
    return Date(timeIntervalSince1970: Double(seconds * 1000 + milli) / 1000)
  }
}

extension KeyedEncodingContainer {
  /// UUID는 소문자 문자열로 낸다(`UUID.uuidString`은 대문자다).
  mutating func encodeID(_ id: UUID, forKey key: Key) throws {
    try encode(id.uuidString.lowercased(), forKey: key)
  }

  /// 없으면 키를 생략하지 않고 `null`로 낸다.
  mutating func encodeOptionalID(_ id: UUID?, forKey key: Key) throws {
    try encode(id?.uuidString.lowercased(), forKey: key)
  }
}
