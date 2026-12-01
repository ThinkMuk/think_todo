import Foundation

/// `SyncAPI`를 계약 5장의 HTTP 호출로 구현한다. 모든 요청에 `Authorization: Bearer <키>`를 붙인다.
/// 401을 받으면 다시 보내거나 키를 갱신하지 않고 곧바로 `.unauthorized`를 던진다(서버가 키를 거절했다는 뜻이다).
/// 실패는 `APIError`로 던진다: 401은 `.unauthorized`, 전송 실패는 `.offline`, 그 밖의 비정상 응답은 `.server(status:)`.
/// 키는 로그나 오류에 남기지 않는다.
public struct HTTPSyncAPI: SyncAPI {
  private let baseURL: URL
  private let apiKey: String
  private let transport: any HTTPTransport

  public init(baseURL: URL, apiKey: String, transport: any HTTPTransport) {
    self.baseURL = baseURL
    self.apiKey = apiKey
    self.transport = transport
  }

  public func push(_ changes: ChangeSet) async throws -> PushResult {
    let request = try APIRoute.postJSON(base: baseURL, path: "sync/push", body: PushBody(changes: changes))
    let (data, response) = try await send(request)
    return try Self.decode(PushResponse.self, from: data, response: response).result
  }

  public func pull(since: Int64, limit: Int) async throws -> PullResult {
    let request = try APIRoute.get(
      base: baseURL, path: "sync/pull",
      query: [URLQueryItem(name: "since", value: String(since)), URLQueryItem(name: "limit", value: String(limit))])
    let (data, response) = try await send(request)
    return try Self.decode(PullResult.self, from: data, response: response)
  }

  /// 키를 붙여 한 번 보낸다. 전송이 끝나지 못한 모든 실패(연결 실패, 시간 초과 등)는 `.offline`이다. 작업 취소는 그대로 전달한다.
  private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    do {
      return try await transport.send(APIRoute.bearer(request, apiKey: apiKey))
    } catch let error as APIError {
      throw error
    } catch let error as CancellationError {
      throw error
    } catch {
      throw APIError.offline
    }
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

/// 키가 출력에 섞이지 않게 한다. 기본 리플렉션은 저장 프로퍼티를 그대로 찍으므로
/// `"\(api)"`, `print(api)`, `dump(api)` 어느 쪽으로도 키가 나오지 않도록 둘 다 막는다.
extension HTTPSyncAPI: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
  public var description: String { "HTTPSyncAPI(\(baseURL.absoluteString))" }
  public var debugDescription: String { description }
  public var customMirror: Mirror { Mirror(self, children: ["baseURL": baseURL]) }
}
