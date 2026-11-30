import Foundation
import Testing

@testable import ThinkTodoCore

private let baseURL = URL(string: "https://todo.test")!

// 시각 2026-11-30T05:04:51.349Z / 05:19:51.349Z
private let oldTokens = Tokens(
  accessToken: "test-access-old", refreshToken: "test-refresh-old",
  accessExpiresAt: Date(timeIntervalSince1970: 1_796_015_091.349))
private let newTokens = Tokens(
  accessToken: "test-access-new", refreshToken: "test-refresh-new",
  accessExpiresAt: Date(timeIntervalSince1970: 1_796_015_991.349))

private let newTokensJSON = """
  {"accessToken":"test-access-new","refreshToken":"test-refresh-new","accessExpiresAt":"2026-11-30T05:19:51.349Z"}
  """

/// `authorized`에 넘기는 보호된 요청(본문이 있는 POST라서 재전송 때 본문이 그대로인지 볼 수 있다).
private func protectedRequest(path: String = "/api/v1/sync/push") -> URLRequest {
  var request = URLRequest(url: baseURL.appending(path: path))
  request.httpMethod = "POST"
  request.httpBody = Data(#"{"changes":{}}"#.utf8)
  request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
  return request
}

private func pullRequest(since: Int) -> URLRequest {
  URLRequest(url: URL(string: "https://todo.test/api/v1/sync/pull?since=\(since)&limit=500")!)
}

private func jsonBody(_ request: URLRequest) throws -> [String: String] {
  let data = try #require(request.httpBody)
  return try #require(try JSONSerialization.jsonObject(with: data) as? [String: String])
}

@Suite struct AuthClientTests {
  // MARK: - 로그인

  @Test func loginStoresTokens() async throws {
    let transport = ScriptedTransport([
      .response(
        status: 200,
        body: """
          {"accessToken":"test-access-1","refreshToken":"test-refresh-1","accessExpiresAt":"2026-11-30T05:19:51.349Z"}
          """)
    ])
    let store = InMemoryTokenStore()
    let auth = AuthClient(baseURL: baseURL, transport: transport, tokens: store)
    #expect(await auth.isLoggedIn == false)

    try await auth.login(username: "test-user", password: "test-password")

    #expect(
      await store.load()
        == Tokens(
          accessToken: "test-access-1", refreshToken: "test-refresh-1",
          accessExpiresAt: Date(timeIntervalSince1970: 1_796_015_991.349)))
    #expect(await auth.isLoggedIn)

    let requests = await transport.requests
    #expect(requests.count == 1)
    let request = try #require(requests.first)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.absoluteString == "https://todo.test/api/v1/auth/login")
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json; charset=utf-8")
    #expect(try jsonBody(request) == ["username": "test-user", "password": "test-password"])
  }

  @Test func loginFailureThrowsUnauthorized() async throws {
    // 계약 5장: 로그인 실패 401은 본문이 없다.
    let transport = ScriptedTransport([.response(status: 401)])
    let store = InMemoryTokenStore()
    let auth = AuthClient(baseURL: baseURL, transport: transport, tokens: store)

    await #expect(throws: APIError.unauthorized) {
      try await auth.login(username: "test-user", password: "wrong-password")
    }
    #expect(await store.load() == nil)
    #expect(await auth.isLoggedIn == false)
  }

  @Test func loginServerErrorThrowsServerStatus() async throws {
    let transport = ScriptedTransport([.response(status: 503)])
    let auth = AuthClient(baseURL: baseURL, transport: transport, tokens: InMemoryTokenStore())

    await #expect(throws: APIError.server(status: 503)) {
      try await auth.login(username: "test-user", password: "test-password")
    }
  }

  @Test func logoutClearsTokens() async throws {
    let store = InMemoryTokenStore(oldTokens)
    let auth = AuthClient(baseURL: baseURL, transport: ScriptedTransport([]), tokens: store)
    #expect(await auth.isLoggedIn)

    await auth.logout()

    #expect(await store.load() == nil)
    #expect(await auth.isLoggedIn == false)
  }

  // MARK: - 401 -> 리프레시 1회 -> 재시도

  @Test func refreshesOnceOn401ThenRetries() async throws {
    let transport = ScriptedTransport([
      .response(status: 401),
      .response(status: 200, body: newTokensJSON),
      .response(status: 200, body: #"{"ok":true}"#),
    ])
    let store = InMemoryTokenStore(oldTokens)
    let auth = AuthClient(baseURL: baseURL, transport: transport, tokens: store)
    let original = protectedRequest()

    let (data, response) = try await auth.authorized(original)

    #expect(response.statusCode == 200)
    #expect(String(decoding: data, as: UTF8.self) == #"{"ok":true}"#)
    #expect(await store.load() == newTokens)

    let requests = await transport.requests
    #expect(requests.map { $0.url?.path } == ["/api/v1/sync/push", "/api/v1/auth/refresh", "/api/v1/sync/push"])
    // 처음에는 옛 액세스 토큰, 재시도에는 새 액세스 토큰.
    #expect(requests[0].value(forHTTPHeaderField: "Authorization") == "Bearer test-access-old")
    #expect(requests[2].value(forHTTPHeaderField: "Authorization") == "Bearer test-access-new")
    // 리프레시 요청은 리프레시 토큰만 본문에 싣는다.
    #expect(requests[1].httpMethod == "POST")
    #expect(requests[1].value(forHTTPHeaderField: "Authorization") == nil)
    #expect(try jsonBody(requests[1]) == ["refreshToken": "test-refresh-old"])
    // 같은 요청을 다시 보낸다(경로, 메서드, 본문이 그대로).
    #expect(requests[2].url == requests[0].url)
    #expect(requests[2].httpMethod == requests[0].httpMethod)
    #expect(requests[2].httpBody == original.httpBody)
  }

  @Test func refreshFailureClearsTokensAndThrowsUnauthorized() async throws {
    let transport = ScriptedTransport([.response(status: 401), .response(status: 401)])
    let store = InMemoryTokenStore(oldTokens)
    let auth = AuthClient(baseURL: baseURL, transport: transport, tokens: store)

    await #expect(throws: APIError.unauthorized) {
      try await auth.authorized(protectedRequest())
    }

    #expect(await store.load() == nil)
    #expect(await auth.isLoggedIn == false)
    // 리프레시가 거절되면 원 요청을 다시 보내지 않는다.
    #expect(await transport.requests.map { $0.url?.path } == ["/api/v1/sync/push", "/api/v1/auth/refresh"])
  }

  @Test func refreshServerErrorKeepsTokens() async throws {
    let transport = ScriptedTransport([.response(status: 401), .response(status: 500)])
    let store = InMemoryTokenStore(oldTokens)
    let auth = AuthClient(baseURL: baseURL, transport: transport, tokens: store)

    await #expect(throws: APIError.server(status: 500)) {
      try await auth.authorized(protectedRequest())
    }
    #expect(await store.load() == oldTokens)
  }

  @Test func refreshNetworkFailureKeepsTokens() async throws {
    let transport = ScriptedTransport([.response(status: 401), .failure(URLError(.notConnectedToInternet))])
    let store = InMemoryTokenStore(oldTokens)
    let auth = AuthClient(baseURL: baseURL, transport: transport, tokens: store)

    await #expect(throws: APIError.offline) {
      try await auth.authorized(protectedRequest())
    }
    #expect(await store.load() == oldTokens)
  }

  @Test func secondUnauthorizedAfterRefreshStopsWithoutAnotherRefresh() async throws {
    let transport = ScriptedTransport([
      .response(status: 401),
      .response(status: 200, body: newTokensJSON),
      .response(status: 401),
    ])
    let store = InMemoryTokenStore(oldTokens)
    let auth = AuthClient(baseURL: baseURL, transport: transport, tokens: store)

    await #expect(throws: APIError.unauthorized) {
      try await auth.authorized(protectedRequest())
    }

    #expect(await transport.requests.count == 3)
    #expect(await store.load() == newTokens)
  }

  @Test func withoutTokensThrowsUnauthorizedAndSendsNothing() async throws {
    let transport = ScriptedTransport([])
    let auth = AuthClient(baseURL: baseURL, transport: transport, tokens: InMemoryTokenStore())

    await #expect(throws: APIError.unauthorized) {
      try await auth.authorized(protectedRequest())
    }
    #expect(await transport.requests.isEmpty)
  }

  @Test func nonUnauthorizedStatusIsReturnedAsIs() async throws {
    let transport = ScriptedTransport([.response(status: 400, body: #"{"error":"bad"}"#)])
    let auth = AuthClient(baseURL: baseURL, transport: transport, tokens: InMemoryTokenStore(oldTokens))

    let (data, response) = try await auth.authorized(protectedRequest())

    #expect(response.statusCode == 400)
    #expect(String(decoding: data, as: UTF8.self) == #"{"error":"bad"}"#)
    #expect(await transport.requests.count == 1)
  }

  // MARK: - 동시 요청

  @Test func concurrentRequestsShareOneRefresh() async throws {
    let count = 8
    // 서버는 이 클라이언트의 토큰을 이미 만료로 본다. 리프레시는 요청 8개가 모두 401을 받은 뒤에야 응답한다.
    let backend = RotatingBackend(
      validAccess: "test-access-expired-on-server", validRefresh: oldTokens.refreshToken,
      refreshWaitsForStaleArrivals: count)
    let store = InMemoryTokenStore(oldTokens)
    let auth = AuthClient(baseURL: baseURL, transport: backend, tokens: store)

    let statuses = try await withThrowingTaskGroup(of: Int.self) { group in
      for index in 0..<count {
        group.addTask { try await auth.authorized(pullRequest(since: index)).1.statusCode }
      }
      var all: [Int] = []
      for try await status in group { all.append(status) }
      return all
    }

    #expect(statuses == Array(repeating: 200, count: count))
    #expect(await backend.refreshCalls == 1)
    // 리프레시 토큰은 회전하므로 두 번 쓰면 두 번째가 거절된다.
    #expect(await backend.rejectedRefreshCalls == 0)
    #expect(await store.load() == RotatingBackend.rotatedTokens(1))
    // 재시도는 모두 새 액세스 토큰으로 나갔다.
    #expect(await backend.servedAuthorizations == Array(repeating: "Bearer test-access-r1", count: count))
  }

  @Test func staleRequestAfterRefreshReusesNewTokensWithoutRefreshingAgain() async throws {
    // 요청 B는 옛 토큰으로 나가 서버에 도착했지만 401 응답은 A의 리프레시가 모두 끝난 뒤에야 B에 닿는다.
    let backend = RotatingBackend(
      validAccess: "test-access-expired-on-server", validRefresh: oldTokens.refreshToken,
      refreshWaitsForStaleArrivals: 2, heldQuery: "since=2&limit=500")
    let store = InMemoryTokenStore(oldTokens)
    let auth = AuthClient(baseURL: baseURL, transport: backend, tokens: store)

    let first = Task { try await auth.authorized(pullRequest(since: 1)).1.statusCode }
    let second = Task { try await auth.authorized(pullRequest(since: 2)).1.statusCode }

    // A의 리프레시와 재시도가 끝나고 B는 아직 401을 못 받은 상태가 될 때까지 기다린다.
    #expect(try await first.value == 200)
    #expect(await backend.heldCount == 1)
    #expect(await store.load() == RotatingBackend.rotatedTokens(1))

    await backend.releaseHeld()

    #expect(try await second.value == 200)
    #expect(await backend.refreshCalls == 1)
    #expect(await backend.rejectedRefreshCalls == 0)
    #expect(await store.load() == RotatingBackend.rotatedTokens(1))
  }
}
