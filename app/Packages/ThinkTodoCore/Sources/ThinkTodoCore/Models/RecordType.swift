import Foundation

/// 계약 5장의 `type` 값과 같은 이름이다.
public enum RecordType: String, Codable, Sendable {
  case category, todo, routine, routineSkip
}
