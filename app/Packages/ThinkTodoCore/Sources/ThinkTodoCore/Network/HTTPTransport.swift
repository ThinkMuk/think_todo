import Foundation

/// 네트워크 전송 한 번. 테스트는 이 프로토콜의 가짜를 넣어 요청을 기록하고 응답을 정한다.
/// 전송이 끝나지 못하면(연결 실패, 시간 초과 등) 던진다. 4xx·5xx 응답은 던지지 않고 그대로 돌려준다.
public protocol HTTPTransport: Sendable {
  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// `URLSession`으로 실제 전송하는 구현.
public struct URLSessionTransport: HTTPTransport {
  private let session: URLSession

  public init(session: URLSession = .shared) {
    self.session = session
  }

  public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    return (data, http)
  }
}

/// 계약 5장의 경로와 요청 모양: 기본 경로 `/api/v1`, JSON(`application/json; charset=utf-8`).
enum APIRoute {
  static let prefix = "api/v1"

  static func url(base: URL, path: String, query: [URLQueryItem] = []) throws -> URL {
    let full = base.appending(path: "\(prefix)/\(path)")
    guard !query.isEmpty else { return full }
    guard var components = URLComponents(url: full, resolvingAgainstBaseURL: false) else {
      throw URLError(.badURL)
    }
    components.queryItems = query
    guard let url = components.url else { throw URLError(.badURL) }
    return url
  }

  static func get(base: URL, path: String, query: [URLQueryItem] = []) throws -> URLRequest {
    var request = URLRequest(url: try url(base: base, path: path, query: query))
    request.httpMethod = "GET"
    request.cachePolicy = .reloadIgnoringLocalCacheData
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  static func postJSON<Body: Encodable>(base: URL, path: String, body: Body) throws -> URLRequest {
    var request = URLRequest(url: try url(base: base, path: path))
    request.httpMethod = "POST"
    request.cachePolicy = .reloadIgnoringLocalCacheData
    request.httpBody = try ContractCoding.encoder().encode(body)
    request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  /// 서버 키를 `Authorization: Bearer <키>`로 붙인 요청을 돌려준다. 키는 헤더에만 싣고 URL이나 본문에 넣지 않는다.
  static func bearer(_ request: URLRequest, apiKey: String) -> URLRequest {
    var signed = request
    signed.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    return signed
  }
}
