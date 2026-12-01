import Foundation

/// 서버와 주고받는 호출이 실패하는 이유. `SyncEngine`은 이 값으로 결과를 가른다.
/// `unauthorized`는 서버가 키를 거절했다(401)는 뜻이다. 다시 보내도 같은 결과라 재시도하지 않는다.
public enum APIError: Error, Equatable { case unauthorized, offline, server(status: Int) }

/// push 응답의 `status`(계약 5장).
public enum PushStatus: String, Codable, Sendable { case applied = "APPLIED", ignored = "IGNORED" }

/// push 응답(계약 5장). `results`는 보낸 레코드마다 하나씩 보낸 순서대로다.
public struct PushResult: Sendable {
  public struct Item: Sendable {
    public let type: RecordType
    public let id: UUID
    public let status: PushStatus

    public init(type: RecordType, id: UUID, status: PushStatus) {
      self.type = type
      self.id = id
      self.status = status
    }
  }

  public let results: [Item]
  /// 계약의 rejected 배열(type 포함)을 HTTPSyncAPI(C5)가 종류별로 나눠 담는다.
  /// IGNORED된 레코드의 서버 쪽 현재 상태이고, 기기는 이것을 4장 규칙으로 로컬에 병합한다.
  public let rejected: ChangeSet
  public let serverSeq: Int64

  public init(results: [Item], rejected: ChangeSet, serverSeq: Int64) {
    self.results = results
    self.rejected = rejected
    self.serverSeq = serverSeq
  }
}

/// pull 응답(계약 5장).
public struct PullResult: Codable, Sendable {
  public let changes: ChangeSet
  /// 이번에 돌려준 레코드 중 가장 큰 `serverSeq`. 돌려준 게 없으면 요청한 `since` 그대로다.
  public let nextSeq: Int64
  public let hasMore: Bool

  public init(changes: ChangeSet, nextSeq: Int64, hasMore: Bool) {
    self.changes = changes
    self.nextSeq = nextSeq
    self.hasMore = hasMore
  }
}

/// 서버 호출. 실패는 `APIError`로 던진다(401 = 서버가 키를 거절함은 `.unauthorized`, 네트워크 실패는 `.offline`).
public protocol SyncAPI: Sendable {
  func push(_ changes: ChangeSet) async throws -> PushResult
  func pull(since: Int64, limit: Int) async throws -> PullResult
}
