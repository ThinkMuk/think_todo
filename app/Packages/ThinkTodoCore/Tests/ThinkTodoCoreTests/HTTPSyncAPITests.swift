import Foundation
import Testing

@testable import ThinkTodoCore

private let baseURL = URL(string: "https://todo.test")!

/// 명백한 가짜 키. 진짜 키 형식을 따르지 않는다.
private let testKey = "test-key-not-a-real-secret"

private let todoID = UUID(uuidString: "3F2B8C1E-5A4D-4E6F-9B7A-1C2D3E4F5A6B")!
private let categoryID = UUID(uuidString: "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE")!

// 2026-11-30T05:04:51.349Z
private let instant = Date(timeIntervalSince1970: 1_796_015_091.349)

private func makeAPI(_ replies: [ScriptedTransport.Reply]) -> (api: HTTPSyncAPI, transport: ScriptedTransport) {
  let transport = ScriptedTransport(replies)
  return (HTTPSyncAPI(baseURL: baseURL, apiKey: testKey, transport: transport), transport)
}

private func sampleTodo() -> Todo {
  Todo(
    id: todoID, date: CalendarDate(year: 2026, month: 12, day: 1), title: "우유 사기", memo: nil,
    categoryId: nil, isDone: false, doneAt: nil, sortOrder: 0, routineId: nil,
    createdAt: instant, updatedAt: instant)
}

private let todoJSON = """
  {"id":"3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b","date":"2026-12-01","title":"우유 사기","memo":null,\
  "categoryId":null,"isDone":false,"doneAt":null,"sortOrder":0,"routineId":null,\
  "createdAt":"2026-11-30T05:04:51.349Z","updatedAt":"2026-11-30T05:04:51.349Z","deletedAt":null}
  """

private let categoryJSON = """
  {"id":"aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee","name":"집","color":"#F2C94C","sortOrder":0,\
  "createdAt":"2026-11-30T05:04:51.349Z","updatedAt":"2026-11-30T05:04:51.349Z","deletedAt":null}
  """

/// 계약 5장의 `rejected` 원소: 레코드 본문에 `type`이 하나 더 붙는다.
private func tagged(_ type: String, _ recordJSON: String) -> String {
  "{\"type\":\"\(type)\"," + recordJSON.dropFirst()
}

private func jsonObject(_ data: Data?) throws -> [String: Any] {
  let data = try #require(data)
  return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Suite struct HTTPSyncAPITests {
  // MARK: - push

  @Test func pushSendsContractJSON() async throws {
    let response = """
      {"results":[{"type":"todo","id":"3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b","status":"APPLIED"}],\
      "rejected":[],"serverSeq":12}
      """
    let (api, transport) = makeAPI([.response(status: 200, body: response)])

    // 할 일 하나만 보내도 나머지 세 키는 빈 배열로 있어야 한다.
    let result = try await api.push(ChangeSet(todos: [sampleTodo()]))

    let requests = await transport.requests
    let request = try #require(requests.first)
    #expect(requests.count == 1)
    #expect(request.httpMethod == "POST")
    #expect(request.url?.path == "/api/v1/sync/push")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(testKey)")
    #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json; charset=utf-8")

    let body = try jsonObject(request.httpBody)
    #expect(body.keys.sorted() == ["changes"])
    let changes = try #require(body["changes"] as? [String: Any])
    #expect(changes.keys.sorted() == ["categories", "routineSkips", "routines", "todos"])
    #expect((changes["categories"] as? [Any])?.isEmpty == true)
    #expect((changes["routines"] as? [Any])?.isEmpty == true)
    #expect((changes["routineSkips"] as? [Any])?.isEmpty == true)

    // 레코드는 계약 1장 그대로: 소문자 id, 밀리초 3자리 Z, null 키 생략 없음.
    let todos = try #require(changes["todos"] as? [[String: Any]])
    let todo = try #require(todos.first)
    #expect(todos.count == 1)
    #expect(todo["id"] as? String == "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b")
    #expect(todo["date"] as? String == "2026-12-01")
    #expect(todo["updatedAt"] as? String == "2026-11-30T05:04:51.349Z")
    for key in ["memo", "categoryId", "doneAt", "routineId", "deletedAt"] {
      #expect(todo.keys.contains(key), "\(key) 키가 없다")
      #expect(todo[key] is NSNull, "\(key)는 null이어야 한다")
    }

    #expect(result.results.map(\.status) == [.applied])
    #expect(result.results.map(\.type) == [.todo])
    #expect(result.results.map(\.id) == [todoID])
    #expect(result.rejected.isEmpty)
    #expect(result.serverSeq == 12)
  }

  @Test func pushEmptyChangeSetStillSendsAllFourKeys() async throws {
    let (api, transport) = makeAPI([.response(status: 200, body: #"{"results":[],"rejected":[],"serverSeq":0}"#)])

    _ = try await api.push(ChangeSet())

    let request = try #require(await transport.requests.first)
    let changes = try #require(try jsonObject(request.httpBody)["changes"] as? [String: Any])
    #expect(changes.keys.sorted() == ["categories", "routineSkips", "routines", "todos"])
    for key in changes.keys { #expect((changes[key] as? [Any])?.isEmpty == true) }
  }

  @Test func pushSplitsRejectedByType() async throws {
    let response = """
      {"results":[\
      {"type":"category","id":"aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee","status":"IGNORED"},\
      {"type":"todo","id":"3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b","status":"IGNORED"}],\
      "rejected":[\(tagged("category", categoryJSON)),\(tagged("todo", todoJSON))],\
      "serverSeq":40}
      """
    let (api, _) = makeAPI([.response(status: 200, body: response)])

    let result = try await api.push(ChangeSet(categories: [], todos: [sampleTodo()]))

    #expect(result.results.map(\.type) == [.category, .todo])
    #expect(result.results.map(\.status) == [.ignored, .ignored])
    #expect(result.rejected.todos == [sampleTodo()])
    #expect(result.rejected.categories.map(\.id) == [categoryID])
    #expect(result.rejected.routines.isEmpty)
    #expect(result.rejected.routineSkips.isEmpty)
    #expect(result.serverSeq == 40)
  }

  @Test func pushBadRequestMapsToServerStatus() async throws {
    let (api, _) = makeAPI([.response(status: 400, body: #"{"error":"형식 오류"}"#)])

    await #expect(throws: APIError.server(status: 400)) {
      try await api.push(ChangeSet(todos: [sampleTodo()]))
    }
  }

  /// 3xx는 성공이 아니다: 본문이 멀쩡해 보여도 상태 코드로 정한다(전송은 리다이렉트를 따라가지 않고 3xx를 그대로 돌려준다).
  @Test(arguments: [301, 302, 307, 308])
  func aRedirectIsNeverSuccess(status: Int) async throws {
    let pushBody = #"{"results":[],"rejected":[],"serverSeq":0}"#
    let pullBody = #"{"changes":{"categories":[],"todos":[],"routines":[],"routineSkips":[]},"nextSeq":0,"hasMore":false}"#
    let (api, _) = makeAPI([.response(status: status, body: pushBody), .response(status: status, body: pullBody)])

    await #expect(throws: APIError.server(status: status)) {
      try await api.push(ChangeSet(todos: [sampleTodo()]))
    }
    await #expect(throws: APIError.server(status: status)) {
      try await api.pull(since: 0, limit: 10)
    }
  }

  @Test func malformedSuccessBodyMapsToServerStatus() async throws {
    let (api, _) = makeAPI([.response(status: 200, body: "not json")])

    await #expect(throws: APIError.server(status: 200)) {
      try await api.push(ChangeSet())
    }
  }

  // MARK: - pull

  @Test func pullBuildsQuery() async throws {
    let response = """
      {"changes":{"categories":[],"todos":[\(todoJSON)],"routines":[],"routineSkips":[]},\
      "nextSeq":9,"hasMore":true}
      """
    let (api, transport) = makeAPI([.response(status: 200, body: response)])

    let result = try await api.pull(since: 7, limit: 500)

    let requests = await transport.requests
    let request = try #require(requests.first)
    #expect(requests.count == 1)
    #expect(request.httpMethod == "GET")
    #expect(request.url?.path == "/api/v1/sync/pull")
    #expect(request.url?.query == "since=7&limit=500")
    #expect(request.httpBody == nil)
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(testKey)")

    #expect(result.changes.todos == [sampleTodo()])
    #expect(result.changes.categories.isEmpty)
    #expect(result.nextSeq == 9)
    #expect(result.hasMore)
  }

  @Test func pullEmptyPageKeepsSince() async throws {
    let response = """
      {"changes":{"categories":[],"todos":[],"routines":[],"routineSkips":[]},"nextSeq":7,"hasMore":false}
      """
    let (api, _) = makeAPI([.response(status: 200, body: response)])

    let result = try await api.pull(since: 7, limit: 100)

    #expect(result.changes.isEmpty)
    #expect(result.nextSeq == 7)
    #expect(result.hasMore == false)
  }

  // MARK: - 오류 매핑

  @Test func networkErrorMapsToOffline() async throws {
    for error in [URLError(.notConnectedToInternet), URLError(.timedOut), URLError(.cannotConnectToHost)] {
      let (api, _) = makeAPI([.failure(error)])
      await #expect(throws: APIError.offline) { try await api.pull(since: 0, limit: 500) }

      let (pushAPI, _) = makeAPI([.failure(error)])
      await #expect(throws: APIError.offline) { try await pushAPI.push(ChangeSet(todos: [sampleTodo()])) }
    }
  }

  @Test func cancellationIsPassedThroughNotMappedToOffline() async throws {
    let (api, _) = makeAPI([.failure(CancellationError())])

    await #expect(throws: CancellationError.self) { try await api.pull(since: 0, limit: 500) }
  }

  @Test func serverErrorMapsToServerStatus() async throws {
    let (api, _) = makeAPI([.response(status: 500)])

    await #expect(throws: APIError.server(status: 500)) { try await api.pull(since: 0, limit: 500) }
  }

  // MARK: - 키

  @Test func sendsTheKeyAsBearerHeader() async throws {
    let pullPage = #"{"changes":{"categories":[],"todos":[],"routines":[],"routineSkips":[]},"nextSeq":0,"hasMore":false}"#
    let (pullAPI, pullTransport) = makeAPI([.response(status: 200, body: pullPage)])
    let (pushAPI, pushTransport) = makeAPI([.response(status: 200, body: #"{"results":[],"rejected":[],"serverSeq":0}"#)])

    _ = try await pullAPI.pull(since: 0, limit: 500)
    _ = try await pushAPI.push(ChangeSet(todos: [sampleTodo()]))

    for transport in [pullTransport, pushTransport] {
      let requests = await transport.requests
      let request = try #require(requests.first)
      #expect(requests.count == 1)
      #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key-not-a-real-secret")
      // 키는 헤더에만 있다. URL이나 본문에는 없다.
      #expect(request.url?.absoluteString.contains(testKey) == false)
      #expect(String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains(testKey) == false)
    }
  }

  @Test func unauthorizedIsThrownWithoutRetry() async throws {
    // 401 하나만 준비한다. 다시 보내면 준비한 응답이 없어 `.offline`으로 바뀌므로, 요청 수도 따로 단언한다.
    let (pullAPI, pullTransport) = makeAPI([.response(status: 401)])
    await #expect(throws: APIError.unauthorized) { try await pullAPI.pull(since: 0, limit: 500) }
    #expect(await pullTransport.requests.map { $0.url?.path } == ["/api/v1/sync/pull"])

    let (pushAPI, pushTransport) = makeAPI([.response(status: 401)])
    await #expect(throws: APIError.unauthorized) { try await pushAPI.push(ChangeSet(todos: [sampleTodo()])) }
    #expect(await pushTransport.requests.map { $0.url?.path } == ["/api/v1/sync/push"])
  }

  @Test func aServerThatChecksTheKeyAcceptsTheRightKeyAndRejectsAWrongOne() async throws {
    let backend = KeyCheckingBackend(expectedKey: testKey)
    let right = HTTPSyncAPI(baseURL: baseURL, apiKey: testKey, transport: backend)
    let wrong = HTTPSyncAPI(baseURL: baseURL, apiKey: "test-key-not-the-expected-one", transport: backend)

    let page = try await right.pull(since: 0, limit: 500)
    #expect(page.changes.isEmpty)
    _ = try await right.push(ChangeSet())

    await #expect(throws: APIError.unauthorized) { try await wrong.pull(since: 0, limit: 500) }
    await #expect(throws: APIError.unauthorized) { try await wrong.push(ChangeSet()) }
    // 틀린 키는 요청 한 번에 끝난다: 맞는 키로 2회 + 틀린 키로 2회.
    #expect(await backend.requests.count == 4)
  }

  @Test func theKeyIsNeverPartOfTheClientsOwnDescription() {
    let (api, _) = makeAPI([])
    var dumped = ""
    dump(api, to: &dumped)
    #expect(!String(describing: api).contains(testKey))
    #expect(!String(reflecting: api).contains(testKey))
    #expect(!dumped.contains(testKey))
  }

  @Test func theKeyIsNeverPartOfAnError() async throws {
    let replies: [ScriptedTransport.Reply] = [
      .response(status: 401), .response(status: 500), .failure(URLError(.timedOut)),
    ]
    for reply in replies {
      let (api, _) = makeAPI([reply])
      do {
        _ = try await api.pull(since: 0, limit: 500)
        Issue.record("실패해야 한다")
      } catch {
        #expect(!String(describing: error).contains(testKey))
        #expect(!String(reflecting: error).contains(testKey))
        #expect(!error.localizedDescription.contains(testKey))
      }
    }
  }
}
