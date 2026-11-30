import Foundation
import Testing

@testable import ThinkTodoCore

private let baseURL = URL(string: "https://todo.test")!

/// 명백한 가짜 키. 진짜 키 형식을 따르지 않는다.
private let testKey = "test-key-not-a-real-secret"

@Suite struct ConnectionCheckTests {
  // MARK: - ok, keyRejected: 키를 검사하는 가짜 서버

  @Test func rightKeyIsOk() async throws {
    let backend = KeyCheckingBackend(expectedKey: testKey)

    let result = await checkConnection(baseURL: baseURL, apiKey: testKey, transport: backend)

    #expect(result == .ok)
    let requests = await backend.requests
    #expect(requests.map { $0.url?.path } == ["/api/v1/health", "/api/v1/sync/pull"])
    #expect(requests.allSatisfy { $0.httpMethod == "GET" })
    // health에는 키를 싣지 않는다. 키는 pull 요청의 헤더에만 있고 URL에는 없다.
    #expect(requests[0].value(forHTTPHeaderField: "Authorization") == nil)
    #expect(requests[1].url?.query == "since=0&limit=1")
    #expect(requests[1].value(forHTTPHeaderField: "Authorization") == "Bearer test-key-not-a-real-secret")
    #expect(requests.allSatisfy { $0.url?.absoluteString.contains(testKey) == false })
  }

  @Test func wrongKeyIsRejected() async throws {
    let backend = KeyCheckingBackend(expectedKey: "test-key-the-server-expects")

    let result = await checkConnection(baseURL: baseURL, apiKey: testKey, transport: backend)

    #expect(result == .keyRejected)
    #expect(await backend.requests.map { $0.url?.path } == ["/api/v1/health", "/api/v1/sync/pull"])
  }

  // MARK: - reachableWithoutKey

  @Test func withoutAKeyOnlyHealthIsCalled() async throws {
    let transport = ScriptedTransport([.response(status: 200)])

    let result = await checkConnection(baseURL: baseURL, apiKey: nil, transport: transport)

    #expect(result == .reachableWithoutKey)
    let requests = await transport.requests
    #expect(requests.count == 1)
    #expect(requests.first?.url?.path == "/api/v1/health")
    #expect(requests.first?.value(forHTTPHeaderField: "Authorization") == nil)
  }

  // MARK: - unreachable

  @Test func healthNetworkFailureIsUnreachable() async throws {
    for error in [URLError(.notConnectedToInternet), URLError(.timedOut), URLError(.cannotConnectToHost)] {
      for key in [nil, testKey] {
        let transport = ScriptedTransport([.failure(error)])

        let result = await checkConnection(baseURL: baseURL, apiKey: key, transport: transport)

        #expect(result == .unreachable)
        // 닿지 않으면 키를 실은 요청은 보내지 않는다.
        #expect(await transport.requests.count == 1)
      }
    }
  }

  @Test func pullNetworkFailureIsUnreachable() async throws {
    let transport = ScriptedTransport([.response(status: 200), .failure(URLError(.timedOut))])

    let result = await checkConnection(baseURL: baseURL, apiKey: testKey, transport: transport)

    #expect(result == .unreachable)
    #expect(await transport.requests.count == 2)
  }

  // MARK: - serverError

  @Test(arguments: [301, 302, 307, 308, 404, 500, 503])
  func healthNot200IsServerError(status: Int) async throws {
    for key in [nil, testKey] {
      let transport = ScriptedTransport([.response(status: status)])

      let result = await checkConnection(baseURL: baseURL, apiKey: key, transport: transport)

      #expect(result == .serverError(status: status))
      #expect(await transport.requests.count == 1)
    }
  }

  @Test(arguments: [302, 307, 403, 500, 502])
  func pullNeitherOkNorUnauthorizedIsServerError(status: Int) async throws {
    let transport = ScriptedTransport([.response(status: 200), .response(status: status)])

    let result = await checkConnection(baseURL: baseURL, apiKey: testKey, transport: transport)

    #expect(result == .serverError(status: status))
  }

  // MARK: - 키가 결과에 남지 않는다

  @Test func theKeyIsNotInAnyResult() async throws {
    let scripts: [[ScriptedTransport.Reply]] = [
      [.response(status: 200), .response(status: 200)],
      [.response(status: 200), .response(status: 401)],
      [.response(status: 200), .response(status: 500)],
      [.response(status: 200), .failure(URLError(.timedOut))],
      [.failure(URLError(.cannotConnectToHost))],
    ]
    for script in scripts {
      let result = await checkConnection(baseURL: baseURL, apiKey: testKey, transport: ScriptedTransport(script))
      #expect(!String(describing: result).contains(testKey))
    }
  }
}
