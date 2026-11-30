import Foundation
import Testing

@testable import ThinkTodoCore

/// 정해 둔 응답을 순서대로 돌려주고 받은 요청을 기록하는 가짜 전송. 실제 네트워크는 쓰지 않는다.
actor ScriptedTransport: HTTPTransport {
  enum Reply: Sendable {
    case response(status: Int, body: String = "")
    case failure(any Error)
  }

  /// 준비한 응답보다 요청이 많을 때 던진다(테스트가 요청 수를 단언하므로 어차피 실패로 드러난다).
  struct Exhausted: Error {}

  private var replies: [Reply]
  private(set) var requests: [URLRequest] = []

  init(_ replies: [Reply]) {
    self.replies = replies
  }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    guard !replies.isEmpty else { throw Exhausted() }
    switch replies.removeFirst() {
    case .failure(let error):
      throw error
    case .response(let status, let body):
      return (Data(body.utf8), httpResponse(for: request, status: status))
    }
  }
}

func httpResponse(for request: URLRequest, status: Int) -> HTTPURLResponse {
  HTTPURLResponse(
    url: request.url ?? URL(string: "https://todo.test")!, statusCode: status, httpVersion: "HTTP/1.1",
    headerFields: ["Content-Type": "application/json; charset=utf-8"])!
}

/// 토큰 회전을 서버처럼 따르는 가짜 전송: 만료된 액세스 토큰은 401이고, 리프레시 토큰은 한 번 쓰면 무효가 된다.
/// 같은 리프레시 토큰을 두 번 쓰면 두 번째는 401이라 `rejectedRefreshCalls`가 올라간다.
actor RotatingBackend: HTTPTransport {
  private var validAccess: String
  private var validRefresh: String
  private var rotations = 0

  /// 리프레시는 만료된 액세스 토큰으로 온 요청이 이만큼 도착한 뒤에 응답한다(요청들이 모두 진행 중임을 보장).
  private let refreshWaitsForStaleArrivals: Int
  /// 이 쿼리로 온 만료 요청은 `releaseHeld()`가 불릴 때까지 401 응답을 내보내지 않는다.
  private let heldQuery: String?
  private var held: [CheckedContinuation<Void, Never>] = []

  private(set) var refreshCalls = 0
  private(set) var rejectedRefreshCalls = 0
  private(set) var staleArrivals = 0
  /// 200을 돌려준 요청의 `Authorization` 헤더 값.
  private(set) var servedAuthorizations: [String] = []

  init(
    validAccess: String, validRefresh: String, refreshWaitsForStaleArrivals: Int = 0,
    heldQuery: String? = nil
  ) {
    self.validAccess = validAccess
    self.validRefresh = validRefresh
    self.refreshWaitsForStaleArrivals = refreshWaitsForStaleArrivals
    self.heldQuery = heldQuery
  }

  /// 리프레시가 한 번 돈 뒤 서버가 유효하다고 보는 토큰 쌍(`rotation` 번째).
  static func rotatedTokens(_ rotation: Int) -> Tokens {
    Tokens(
      accessToken: "test-access-r\(rotation)", refreshToken: "test-refresh-r\(rotation)",
      accessExpiresAt: Date(timeIntervalSince1970: 1_796_015_991.349))
  }

  var heldCount: Int { held.count }

  func releaseHeld() {
    let waiting = held
    held = []
    for continuation in waiting { continuation.resume() }
  }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    if request.url?.path == "/api/v1/auth/refresh" { return await refresh(request) }

    let authorization = request.value(forHTTPHeaderField: "Authorization") ?? ""
    guard authorization == "Bearer \(validAccess)" else {
      staleArrivals += 1
      if let heldQuery, request.url?.query == heldQuery {
        await withCheckedContinuation { held.append($0) }
      }
      return (Data(), httpResponse(for: request, status: 401))
    }
    servedAuthorizations.append(authorization)
    return (Data(#"{"ok":true}"#.utf8), httpResponse(for: request, status: 200))
  }

  private func refresh(_ request: URLRequest) async -> (Data, HTTPURLResponse) {
    refreshCalls += 1
    let deadline = ContinuousClock.now + .seconds(5)
    while staleArrivals < refreshWaitsForStaleArrivals, ContinuousClock.now < deadline {
      try? await Task.sleep(for: .milliseconds(2))
    }
    // 기다리던 요청이 다 오지 않은 채 시간이 다 됐다면 동시성 가정이 깨진 것이니 조용히 넘기지 않고 테스트를 실패시킨다.
    if staleArrivals < refreshWaitsForStaleArrivals {
      Issue.record(
        "리프레시 전에 만료 요청 \(refreshWaitsForStaleArrivals)개를 기다렸지만 \(staleArrivals)개만 도착했다")
    }

    let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }
    guard body?["refreshToken"] == validRefresh else {
      rejectedRefreshCalls += 1
      return (Data(), httpResponse(for: request, status: 401))
    }
    rotations += 1
    let issued = Self.rotatedTokens(rotations)
    validAccess = issued.accessToken
    validRefresh = issued.refreshToken
    let json = """
      {"accessToken":"\(issued.accessToken)","refreshToken":"\(issued.refreshToken)",\
      "accessExpiresAt":"2026-11-30T05:19:51.349Z"}
      """
    return (Data(json.utf8), httpResponse(for: request, status: 200))
  }
}
