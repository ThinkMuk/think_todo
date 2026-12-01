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

/// 서버가 기대하는 키를 따르는 가짜 전송: `/api/v1/health`는 키 없이 200이고, `sync/pull`과 `sync/push`는 `Authorization`이
/// `Bearer <기대하는 키>`와 정확히 같을 때만 200이다. 아니면 본문 없는 401이다(헤더 없음, 스킴 틀림, 키 틀림이 모두 같다).
/// 다른 경로는 404다. 받은 요청은 전부 기록한다. 200 본문은 빈 pull 응답과 빈 push 응답이다.
actor KeyCheckingBackend: HTTPTransport {
  private let expectedKey: String
  private(set) var requests: [URLRequest] = []

  init(expectedKey: String) {
    self.expectedKey = expectedKey
  }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    requests.append(request)
    switch request.url?.path {
    case "/api/v1/health":
      return (Data(#"{"status":"UP"}"#.utf8), httpResponse(for: request, status: 200))
    case "/api/v1/sync/pull", "/api/v1/sync/push":
      guard request.value(forHTTPHeaderField: "Authorization") == "Bearer \(expectedKey)" else {
        return (Data(), httpResponse(for: request, status: 401))
      }
      let body =
        request.url?.path == "/api/v1/sync/pull"
        ? #"{"changes":{"categories":[],"todos":[],"routines":[],"routineSkips":[]},"nextSeq":0,"hasMore":false}"#
        : #"{"results":[],"rejected":[],"serverSeq":0}"#
      return (Data(body.utf8), httpResponse(for: request, status: 200))
    default:
      return (Data(), httpResponse(for: request, status: 404))
    }
  }
}
