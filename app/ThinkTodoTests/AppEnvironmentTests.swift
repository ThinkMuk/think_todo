import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 요청 경로마다 정해 둔 응답을 주는 전송. 리프레시 응답은 붙들어 둘 수 있다(`releaseRefresh()`로 보낸다).
/// 로그인은 토큰을 내주고, 그 밖의 요청은 401이다.
actor ScriptedTransport: HTTPTransport {
  private(set) var paths: [String] = []
  private let holdsRefresh: Bool
  private var heldRefresh: CheckedContinuation<Void, Never>?

  init(holdsRefresh: Bool = false) {
    self.holdsRefresh = holdsRefresh
  }

  var refreshIsHeld: Bool { heldRefresh != nil }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    guard let url = request.url else { throw URLError(.badURL) }
    paths.append(url.path)
    if url.path.hasSuffix("/auth/refresh") {
      if holdsRefresh { await withCheckedContinuation { heldRefresh = $0 } }
      return (Self.tokens("refreshed"), Self.response(url, status: 200))
    }
    if url.path.hasSuffix("/auth/login") {
      return (Self.tokens("login"), Self.response(url, status: 200))
    }
    return (Data(), Self.response(url, status: 401))
  }

  func releaseRefresh() {
    heldRefresh?.resume()
    heldRefresh = nil
  }

  private static func tokens(_ tag: String) -> Data {
    Data(
      #"{"accessToken":"access-\#(tag)","refreshToken":"refresh-\#(tag)","accessExpiresAt":"2030-01-01T00:00:00.000Z"}"#
        .utf8)
  }

  private static func response(_ url: URL, status: Int) -> HTTPURLResponse {
    HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
  }
}

/// `save`가 불린 횟수를 센다.
actor CountingTokenStore: TokenStore {
  private var tokens: Tokens?
  private(set) var saveCount = 0

  func load() async -> Tokens? { tokens }

  func save(_ tokens: Tokens?) async {
    saveCount += 1
    self.tokens = tokens
  }
}

/// 다른 액터에서 도는 일이 조건에 이를 때까지 기다린다(최대 2초).
@MainActor
func waitUntil(_ condition: @MainActor () async -> Bool) async -> Bool {
  for _ in 0..<200 {
    if await condition() { return true }
    try? await Task.sleep(for: .milliseconds(10))
  }
  return false
}

@MainActor
@Suite struct AppEnvironmentServerChangeTests {
  private let oldServer = URL(string: "http://127.0.0.1:8080")!
  private let newServer = URL(string: "http://192.168.0.2:8080")!
  private let seeded = Tokens(
    accessToken: "old-access", refreshToken: "old-refresh", accessExpiresAt: Date(timeIntervalSince1970: 1_900_000_000))

  @Test func changingTheServerClearsTheTokens() async throws {
    let tokenStore = InMemoryTokenStore()
    let environment = try AppEnvironment(mode: .test, tokenStore: tokenStore)
    #expect(await environment.setServerURL(oldServer))
    await tokenStore.save(seeded)

    #expect(await environment.setServerURL(newServer))

    #expect(await tokenStore.load() == nil)
    #expect(await environment.auth?.isLoggedIn == false)
  }

  @Test func savingTheSameServerKeepsTheTokens() async throws {
    let tokenStore = InMemoryTokenStore()
    let environment = try AppEnvironment(mode: .test, tokenStore: tokenStore)
    #expect(await environment.setServerURL(oldServer))
    await tokenStore.save(seeded)

    #expect(await environment.setServerURL(oldServer))

    #expect(await tokenStore.load() == seeded)
  }

  // MARK: - 받은 위치

  /// 서버에서 7번까지 받았고, 로컬에는 올리지 못한 할 일이 하나 있는 환경.
  private func makeSyncedEnvironment(tokenStore: any TokenStore = InMemoryTokenStore()) async throws
    -> (environment: AppEnvironment, todoID: UUID)
  {
    let environment = try AppEnvironment(mode: .test, tokenStore: tokenStore)
    #expect(await environment.setServerURL(oldServer))
    let todo = try await environment.service.addTodo(
      title: "빨래", date: CalendarDate(year: 2026, month: 12, day: 1), categoryId: nil)
    try await environment.store.setLastPulledSeq(7)
    return (environment, todo.id)
  }

  private func expectLocalDataKept(_ environment: AppEnvironment, todoID: UUID) async throws {
    #expect(try await environment.store.fetchAll().todos.map(\.id) == [todoID])
    #expect(try await environment.store.pending(limit: 100).todos.map(\.id) == [todoID])
  }

  @Test func changingTheServerResetsThePullPositionAndKeepsLocalData() async throws {
    let (environment, todoID) = try await makeSyncedEnvironment()

    #expect(await environment.setServerURL(newServer))

    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
  }

  @Test func disconnectingFromTheServerResetsThePullPosition() async throws {
    let (environment, todoID) = try await makeSyncedEnvironment()

    #expect(await environment.setServerURL(nil))

    #expect(try await environment.store.lastPulledSeq() == 0)
    try await expectLocalDataKept(environment, todoID: todoID)
  }

  @Test func savingTheSameServerKeepsThePullPosition() async throws {
    let (environment, _) = try await makeSyncedEnvironment()

    #expect(await environment.setServerURL(oldServer))
    // 경로가 달라도 원점이 같으면 같은 서버다.
    #expect(await environment.setServerURL(URL(string: "http://127.0.0.1:8080/api/v1")))

    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func aRejectedServerAddressKeepsThePullPosition() async throws {
    let (environment, _) = try await makeSyncedEnvironment()

    #expect(await environment.setServerURL(URL(string: "ftp://127.0.0.1:8080")) == false)

    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func logoutResetsThePullPositionAndKeepsTokensClearedAndLocalData() async throws {
    let tokenStore = InMemoryTokenStore()
    let (environment, todoID) = try await makeSyncedEnvironment(tokenStore: tokenStore)
    await tokenStore.save(seeded)

    await environment.logout()

    #expect(try await environment.store.lastPulledSeq() == 0)
    #expect(await tokenStore.load() == nil)
    try await expectLocalDataKept(environment, todoID: todoID)
  }

  @Test func logoutWithoutAServerResetsThePullPositionToo() async throws {
    let environment = try AppEnvironment(mode: .test)
    try await environment.store.setLastPulledSeq(7)
    #expect(environment.auth == nil)

    await environment.logout()

    #expect(try await environment.store.lastPulledSeq() == 0)
  }

  @Test func theSchedulersLogoutConnectionResetsThePullPosition() async throws {
    // 서버가 토큰을 거절해 스케줄러가 로그아웃시키는 경로도 같은 `logout()`을 지난다.
    let tokenStore = InMemoryTokenStore()
    let (environment, todoID) = try await makeSyncedEnvironment(tokenStore: tokenStore)
    await tokenStore.save(seeded)

    await EnvironmentSyncConnection(environment).logout()

    #expect(try await environment.store.lastPulledSeq() == 0)
    #expect(await tokenStore.load() == nil)
    try await expectLocalDataKept(environment, todoID: todoID)
  }

  @Test func aRefreshStillInFlightForTheOldServerCannotStoreItsTokens() async throws {
    let transport = ScriptedTransport(holdsRefresh: true)
    let tokenStore = InMemoryTokenStore()
    let environment = try AppEnvironment(mode: .test, transport: transport, tokenStore: tokenStore)
    #expect(await environment.setServerURL(oldServer))
    await tokenStore.save(seeded)
    let sync = try #require(environment.sync)

    // 옛 서버에서 동기화가 401을 받아 리프레시 응답을 기다리는 사이 주소를 바꾼다.
    let run = Task { await sync.syncNow() }
    #expect(await waitUntil { await transport.refreshIsHeld })
    #expect(await environment.setServerURL(newServer))
    await transport.releaseRefresh()
    let outcome = await run.value

    #expect(outcome == .unauthorized)
    #expect(await tokenStore.load() == nil, "옛 서버가 늦게 내준 토큰이 새 서버 연결에 남지 않는다")
  }
}
