import Foundation

/// "연결 확인"의 결과. 서버에 닿는지와 키가 맞는지를 가른다.
public enum ConnectionCheckResult: Equatable, Sendable {
  /// 서버에 닿았고 서버가 키를 받아들였다.
  case ok
  /// 서버에 닿았다. 키가 없어 키가 맞는지는 확인하지 못했다.
  case reachableWithoutKey
  /// 서버에 닿았지만 서버가 키를 거절했다(401).
  case keyRejected
  /// 서버에 닿지 못했다(연결 실패, 시간 초과 등).
  case unreachable
  /// 서버가 기대와 다른 상태로 답했다.
  case serverError(status: Int)
}

/// 서버에 닿는지, 그리고 키가 맞는지를 확인한다. 서버 데이터를 바꾸지 않는 읽기 요청만 보낸다.
///
/// 1. `GET api/v1/health`(키 없이): 전송이 끝나지 못하면 `.unreachable`, 200이 아니면 `.serverError`.
///    health는 키를 보지 않아 이것만으로는 키를 확인할 수 없다.
/// 2. 키가 없으면(`nil`) 여기서 `.reachableWithoutKey`.
/// 3. 키가 있으면 `GET api/v1/sync/pull?since=0&limit=1`을 키를 붙여 보낸다: 200 `.ok`, 401 `.keyRejected`,
///    그 밖은 `.serverError`, 전송 실패는 `.unreachable`.
///
/// 던지지 않는다. 작업이 취소돼 전송이 끝나지 못한 경우도 `.unreachable`이므로, 호출하는 쪽이 결과를 쓰기 전에
/// 취소됐는지 본다. 키는 pull 요청의 `Authorization` 헤더에만 싣고, 결과나 로그에 남기지 않는다.
public func checkConnection(
  baseURL: URL, apiKey: String?, transport: any HTTPTransport
) async -> ConnectionCheckResult {
  let healthStatus: Int
  do {
    let health = try APIRoute.get(base: baseURL, path: "health")
    healthStatus = try await transport.send(health).1.statusCode
  } catch {
    return .unreachable
  }
  guard healthStatus == 200 else { return .serverError(status: healthStatus) }
  guard let apiKey else { return .reachableWithoutKey }

  let status: Int
  do {
    let probe = try APIRoute.get(
      base: baseURL, path: "sync/pull",
      query: [URLQueryItem(name: "since", value: "0"), URLQueryItem(name: "limit", value: "1")])
    status = try await transport.send(APIRoute.bearer(probe, apiKey: apiKey)).1.statusCode
  } catch {
    return .unreachable
  }
  switch status {
  case 200: return .ok
  case 401: return .keyRejected
  default: return .serverError(status: status)
  }
}
