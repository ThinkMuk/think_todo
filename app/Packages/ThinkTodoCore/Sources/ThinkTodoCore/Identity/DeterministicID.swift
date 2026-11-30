import CryptoKit
import Foundation

/// 계약 3장의 결정적 id(UUID v5). 같은 루틴·날짜는 어느 기기에서든 같은 id를 낸다.
public enum DeterministicID {
  private static let namespace = UUID(uuidString: "4a8a90ee-3372-595a-9127-3a071a77329e")!

  /// 루틴에서 만든 Todo의 id. 미루기로 `date`가 바뀌어도 처음 후보 날짜로 만든 값을 그대로 쓴다.
  public static func routineTodo(routineId: UUID, date: CalendarDate) -> UUID {
    uuidV5(name: "todo:\(routineId.uuidString.lowercased()):\(date.string)")
  }

  public static func routineSkip(routineId: UUID, date: CalendarDate) -> UUID {
    uuidV5(name: "skip:\(routineId.uuidString.lowercased()):\(date.string)")
  }

  private static func uuidV5(name: String) -> UUID {
    var input = withUnsafeBytes(of: namespace.uuid) { Array($0) }
    input.append(contentsOf: Array(name.utf8))
    var bytes = Array(Insecure.SHA1.hash(data: input).prefix(16))
    bytes[6] = (bytes[6] & 0x0F) | 0x50  // 버전 5
    bytes[8] = (bytes[8] & 0x3F) | 0x80  // RFC 4122 variant
    return UUID(
      uuid: (
        bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
        bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
      ))
  }
}
