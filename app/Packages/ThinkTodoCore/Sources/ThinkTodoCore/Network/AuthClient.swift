import Foundation

/// 로그인, 토큰 보관, 인증이 필요한 호출(계약 5장, 6장 5번).
///
/// 401을 받으면 리프레시를 한 번 하고 원 요청을 다시 보낸다. 리프레시도 401이면 토큰을 지우고 `.unauthorized`를 던진다
/// (로컬 데이터는 여기서 다루지 않는다). 리프레시 토큰은 쓸 때마다 회전하므로 같은 것을 두 번 쓰면 두 번째가 실패한다.
/// 그래서 동시에 여러 요청이 401을 받아도 리프레시는 한 번만 나가고, 나머지는 그 결과를 기다려 쓴다.
/// 토큰과 비밀번호는 로그에 남기지 않는다.
public actor AuthClient {
  private let baseURL: URL
  private let transport: any HTTPTransport
  private let tokenStore: any TokenStore
  /// 진행 중인 리프레시. 있으면 새로 시작하지 않고 이것을 기다린다.
  private var refreshTask: Task<Tokens, any Error>?
  /// 로그인·로그아웃마다 올라간다. 리프레시가 진행되는 사이에 로그아웃하거나 다시 로그인했는지 가른다.
  private var sessionEpoch = 0

  public init(baseURL: URL, transport: any HTTPTransport, tokens: any TokenStore) {
    self.baseURL = baseURL
    self.transport = transport
    self.tokenStore = tokens
  }

  public var isLoggedIn: Bool {
    get async { await tokenStore.load() != nil }
  }

  /// 성공하면 토큰을 저장한다. 계정이 틀리면 `.unauthorized`(본문 없는 401).
  public func login(username: String, password: String) async throws {
    let request = try APIRoute.postJSON(
      base: baseURL, path: "auth/login", body: LoginBody(username: username, password: password))
    let (data, response) = try await perform(request)
    let issued = try Self.issuedTokens(from: data, response: response)
    sessionEpoch += 1
    await tokenStore.save(issued)
  }

  /// 토큰만 지운다. 저장소를 모르는 쪽이라 받은 위치(`lastPulledSeq`)를 되돌리는 일은 부르는 쪽이 한다
  /// (앱은 `AppEnvironment.logout()`).
  public func logout() async {
    sessionEpoch += 1
    await tokenStore.save(nil)
  }

  /// 액세스 토큰을 붙여 보낸다. 401이면 리프레시를 한 번 하고 같은 요청을 다시 보낸다.
  /// 토큰이 없거나, 리프레시가 401이거나, 새 토큰으로 다시 보내도 401이면 `.unauthorized`를 던진다.
  /// 그 밖의 응답(4xx·5xx 포함)은 그대로 돌려주므로 호출하는 쪽이 해석한다.
  func authorized(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    guard let current = await tokenStore.load() else { throw APIError.unauthorized }
    let first = try await perform(Self.signed(request, with: current.accessToken))
    guard first.1.statusCode == 401 else { return first }

    let refreshed = try await refreshedTokens(replacing: current.accessToken)
    let retry = try await perform(Self.signed(request, with: refreshed.accessToken))
    if retry.1.statusCode == 401 { throw APIError.unauthorized }
    return retry
  }

  // MARK: - 리프레시

  /// `stale`은 401을 받은 요청이 쓴 액세스 토큰이다. 진행 중인 리프레시가 있으면 그 결과를 기다린다.
  /// 확인(`refreshTask`)과 시작(`refreshTask = task`) 사이에 `await`가 없어서 리프레시가 둘 시작되는 일이 없다.
  private func refreshedTokens(replacing stale: String) async throws -> Tokens {
    if let refreshTask { return try await refreshTask.value }
    // Task 본문은 이 액터의 실행기에서 돌아서, 아래에서 `await`로 양보하기 전에는 시작하지 않는다.
    let task = Task { try await self.refresh(replacing: stale) }
    refreshTask = task
    return try await task.value
  }

  private func refresh(replacing stale: String) async throws -> Tokens {
    defer { refreshTask = nil }
    guard let current = await tokenStore.load() else { throw APIError.unauthorized }
    // 이 요청이 401을 받는 사이에 다른 요청이 이미 갱신했다. 그 토큰을 쓴다(리프레시 토큰을 또 쓰면 실패한다).
    guard current.accessToken == stale else { return current }

    let epoch = sessionEpoch
    let request = try APIRoute.postJSON(
      base: baseURL, path: "auth/refresh", body: RefreshBody(refreshToken: current.refreshToken))
    let (data, response) = try await perform(request)
    // 응답을 기다리는 사이 로그아웃하거나 다시 로그인했다면 이 결과는 버린다(새 세션의 토큰을 덮어쓰거나 지우지 않는다).
    guard epoch == sessionEpoch else { throw APIError.unauthorized }

    if response.statusCode == 401 {
      await tokenStore.save(nil)
      throw APIError.unauthorized
    }
    let issued = try Self.issuedTokens(from: data, response: response)
    await tokenStore.save(issued)
    return issued
  }

  // MARK: - 전송

  /// 전송이 끝나지 못한 모든 실패(연결 실패, 시간 초과 등)는 `.offline`이다. 작업 취소는 그대로 전달한다.
  private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    do {
      return try await transport.send(request)
    } catch let error as APIError {
      throw error
    } catch let error as CancellationError {
      throw error
    } catch {
      throw APIError.offline
    }
  }

  private static func signed(_ request: URLRequest, with accessToken: String) -> URLRequest {
    var signed = request
    signed.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
    return signed
  }

  /// 로그인·리프레시 응답을 읽는다. 401은 본문이 없다.
  private static func issuedTokens(from data: Data, response: HTTPURLResponse) throws -> Tokens {
    switch response.statusCode {
    case 200..<300:
      do {
        return try ContractCoding.decoder().decode(Tokens.self, from: data)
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

private struct LoginBody: Encodable {
  let username: String
  let password: String
}

private struct RefreshBody: Encodable {
  let refreshToken: String
}
