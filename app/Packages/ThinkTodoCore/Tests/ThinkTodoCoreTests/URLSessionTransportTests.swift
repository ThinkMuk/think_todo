import Foundation
import Testing
import os

@testable import ThinkTodoCore

/// 첫 호스트로 온 요청에 302를 돌려주고, 따라가면 두 번째 호스트가 200을 돌려주는 가짜 네트워크(`URLProtocol`).
/// 어느 주소로 요청이 나갔는지를 기록한다. 실제 네트워크는 쓰지 않는다.
private final class RedirectingProtocol: URLProtocol, @unchecked Sendable {
  static let firstHost = "redirect-first.test"
  static let secondHost = "redirect-second.test"
  private static let seen = OSAllocatedUnfairLock<[URL]>(initialState: [])

  static var requestedURLs: [URL] { seen.withLock { $0 } }

  override class func canInit(with request: URLRequest) -> Bool {
    request.url?.host == firstHost || request.url?.host == secondHost
  }

  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    guard let url = request.url else { return }
    Self.seen.withLock { $0.append(url) }

    if url.host == Self.firstHost {
      let target = URL(string: "https://\(Self.secondHost)/api/v1/sync/pull?since=0&limit=1")!
      let redirect = HTTPURLResponse(
        url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": target.absoluteString])!
      // 시스템이 따라가면 이 로딩은 멈추고 두 번째 요청이 나간다. 따라가지 않으면 아래의 302가 그대로 응답이 된다.
      client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: redirect)
      client?.urlProtocol(self, didReceive: redirect, cacheStoragePolicy: .notAllowed)
      client?.urlProtocolDidFinishLoading(self)
    } else {
      let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
      client?.urlProtocol(self, didReceive: ok, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: Data("{}".utf8))
      client?.urlProtocolDidFinishLoading(self)
    }
  }

  override func stopLoading() {}
}

@Suite struct URLSessionTransportTests {
  @Test(.timeLimit(.minutes(1)))
  func aRedirectIsNotFollowedSoTheKeyNeverReachesAnotherHost() async throws {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [RedirectingProtocol.self]
    let transport = URLSessionTransport(session: URLSession(configuration: configuration))
    var request = URLRequest(url: URL(string: "https://\(RedirectingProtocol.firstHost)/api/v1/sync/pull")!)
    request.setValue("Bearer test-key-not-a-real-secret", forHTTPHeaderField: "Authorization")

    let (_, response) = try await transport.send(request)

    #expect(response.statusCode == 302, "3xx는 따라가지 않고 그대로 돌려준다")
    let hosts = RedirectingProtocol.requestedURLs.compactMap(\.host)
    #expect(hosts.contains(RedirectingProtocol.firstHost))
    #expect(!hosts.contains(RedirectingProtocol.secondHost), "리다이렉트가 가리키는 호스트로 요청이 나가지 않는다")
  }
}
