import Foundation

/// 바깥 출처에서 온 주소를 열어도 되는지 가린다.
public enum FeedLink {
  /// `http`/`https`이고 호스트가 있는 주소만 돌려준다. 그 밖(`javascript:`, `file:`, 상대 경로)은 nil.
  public static func openable(_ url: URL?) -> URL? {
    guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
    guard let host = url.host(), !host.isEmpty else { return nil }
    return url
  }
}

/// 읽을거리 항목에 붙는 작은 글.
public enum FeedText {
  /// 지난 시간. 1분 미만 "방금", 그다음 "N분 전", "N시간 전", "N일 전". 미래 시각(기기 시계 어긋남)은 "방금".
  public static func ago(_ date: Date, now: Date) -> String {
    let seconds = Int(now.timeIntervalSince(date))
    if seconds < 60 { return "방금" }
    if seconds < 3600 { return "\(seconds / 60)분 전" }
    if seconds < 86_400 { return "\(seconds / 3600)시간 전" }
    return "\(seconds / 86_400)일 전"
  }

  /// 항목 아래 작은 글. "412점 · 댓글 96 · 3시간 전" 꼴이고, 없는 조각은 건너뛴다(GeekNews는 "32분 전"만).
  public static func meta(_ item: FeedItem, now: Date) -> String {
    var parts: [String] = []
    if let score = item.score { parts.append("\(score)점") }
    if let comments = item.comments { parts.append("댓글 \(comments)") }
    if let publishedAt = item.publishedAt { parts.append(ago(publishedAt, now: now)) }
    return parts.joined(separator: " · ")
  }
}

/// `JSONSerialization`이 돌려준 값에서 너그럽게 읽는 도우미. 출처마다 같은 값이 숫자로도 문자열로도 와서
/// 숫자는 숫자·숫자 글자 둘 다 받는다. 참/거짓 값(`true`)은 숫자로 읽지 않는다.
enum FeedJSON {
  static func int(_ value: Any?) -> Int? {
    switch value {
    case let number as NSNumber:
      guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
      let double = number.doubleValue
      guard double.isFinite, abs(double) < 9e15 else { return nil }
      return Int(double)
    case let text as String:
      return Int(text.trimmingCharacters(in: .whitespaces))
    default:
      return nil
    }
  }

  /// 앞뒤 공백을 걷어 낸 글. 비어 있으면 nil.
  static func string(_ value: Any?) -> String? {
    guard let text = value as? String else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  static func object(_ value: Any?) -> [String: Any]? {
    value as? [String: Any]
  }

  static func date(unixSeconds value: Any?) -> Date? {
    guard let seconds = int(value), seconds > 0 else { return nil }
    return Date(timeIntervalSince1970: TimeInterval(seconds))
  }
}
