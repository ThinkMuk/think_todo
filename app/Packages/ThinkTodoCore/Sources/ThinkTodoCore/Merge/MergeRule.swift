import Foundation

public enum MergeDecision: Sendable { case apply, ignore }

/// 계약 4장 병합 규칙. `existing` = 이미 가진 레코드, `incoming` = 새로 받은 레코드.
/// 서버와 기기가 같은 규칙을 쓴다.
public func mergeDecision<R: SyncRecord>(existing: R?, incoming: R) -> MergeDecision {
  // 1. 기존이 없다
  guard let existing else { return .apply }
  // 2. 기존이 삭제됨: 삭제는 항상 이긴다
  if existing.deletedAt != nil { return .ignore }
  // 3. 수신이 삭제됨: updatedAt은 비교하지 않는다(늦게 도착한 오래된 삭제도 이긴다)
  if incoming.deletedAt != nil { return .apply }
  // 4, 5. 밀리초 정밀도로 비교한다(저장·서버와 같은 정밀도). 같거나 이전이면 기존 유지.
  let incomingUpdatedAt = ContractCoding.truncatedToMillis(incoming.updatedAt)
  let existingUpdatedAt = ContractCoding.truncatedToMillis(existing.updatedAt)
  return incomingUpdatedAt > existingUpdatedAt ? .apply : .ignore
}
