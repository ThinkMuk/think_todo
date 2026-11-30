import Foundation

/// `SyncAPI`를 계약 5장의 HTTP 호출로 구현한다. 인증과 401 재시도는 `AuthClient`가 맡는다.
/// 실패는 `APIError`로 던진다: 401은 `.unauthorized`, 전송 실패는 `.offline`, 그 밖의 비정상 응답은 `.server(status:)`.
public struct HTTPSyncAPI: SyncAPI {
  private let baseURL: URL
  private let auth: AuthClient

  public init(baseURL: URL, auth: AuthClient) {
    self.baseURL = baseURL
    self.auth = auth
  }

  public func push(_ changes: ChangeSet) async throws -> PushResult {
    let request = try APIRoute.postJSON(base: baseURL, path: "sync/push", body: PushBody(changes: changes))
    let (data, response) = try await auth.authorized(request)
    return try Self.decode(PushResponse.self, from: data, response: response).result
  }

  public func pull(since: Int64, limit: Int) async throws -> PullResult {
    let request = try APIRoute.get(
      base: baseURL, path: "sync/pull",
      query: [URLQueryItem(name: "since", value: String(since)), URLQueryItem(name: "limit", value: String(limit))])
    let (data, response) = try await auth.authorized(request)
    return try Self.decode(PullResult.self, from: data, response: response)
  }

  /// 2xx만 성공이다. 성공인데 본문을 못 읽으면 서버 쪽 문제라 `.server`로 던진다.
  private static func decode<T: Decodable>(
    _ type: T.Type, from data: Data, response: HTTPURLResponse
  ) throws -> T {
    switch response.statusCode {
    case 200..<300:
      do {
        return try ContractCoding.decoder().decode(T.self, from: data)
      } catch {
        throw APIError.server(status: response.statusCode)
      }
    case 401:
      throw APIError.unauthorized
    default:
      throw APIError.server(status: response.statusCode)
    }
  }
}

// MARK: - 와이어 모양

private struct PushBody: Encodable {
  let changes: ChangeSet
}

private struct PushResponse: Decodable {
  struct Item: Decodable {
    let type: RecordType
    let id: UUID
    let status: PushStatus
  }

  let results: [Item]
  let rejected: [RejectedRecord]
  let serverSeq: Int64

  /// `rejected`는 종류별로 나눠 `ChangeSet`에 담는다.
  var result: PushResult {
    var kept = ChangeSet()
    for record in rejected {
      switch record {
      case .category(let value): kept.categories.append(value)
      case .todo(let value): kept.todos.append(value)
      case .routine(let value): kept.routines.append(value)
      case .routineSkip(let value): kept.routineSkips.append(value)
      }
    }
    return PushResult(
      results: results.map { PushResult.Item(type: $0.type, id: $0.id, status: $0.status) },
      rejected: kept, serverSeq: serverSeq)
  }
}

/// `rejected`의 원소: 레코드 본문에 `type`이 하나 더 붙어 있다. `type`으로 종류를 가려 같은 본문을 그 레코드로 읽는다.
private enum RejectedRecord: Decodable {
  case category(Category)
  case todo(Todo)
  case routine(Routine)
  case routineSkip(RoutineSkip)

  private enum CodingKeys: String, CodingKey { case type }

  init(from decoder: any Decoder) throws {
    let type = try decoder.container(keyedBy: CodingKeys.self).decode(RecordType.self, forKey: .type)
    switch type {
    case .category: self = .category(try Category(from: decoder))
    case .todo: self = .todo(try Todo(from: decoder))
    case .routine: self = .routine(try Routine(from: decoder))
    case .routineSkip: self = .routineSkip(try RoutineSkip(from: decoder))
    }
  }
}
