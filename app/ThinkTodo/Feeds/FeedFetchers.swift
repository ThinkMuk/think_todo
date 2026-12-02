import Foundation
import ThinkTodoCore

/// 실제 네트워크로 본문을 가져온다. 상태 코드는 보지 않고 본문을 그대로 돌려준다(오류 본문은 해석하는 쪽이 가른다).
/// 세션은 ephemeral이고 캐시·쿠키를 두지 않는다: 사람인 주소에는 키가 실려서 디스크나 메모리 캐시에 남기면 안 된다.
struct URLSessionFeedFetcher: FeedFetching {
  private let session: URLSession

  init() {
    session = URLSession(configuration: Self.makeConfiguration())
  }

  static func makeConfiguration() -> URLSessionConfiguration {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 15
    configuration.timeoutIntervalForResource = 15
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.urlCache = nil
    configuration.httpCookieStorage = nil
    configuration.httpShouldSetCookies = false
    return configuration
  }

  func data(for request: URLRequest) async throws -> Data {
    let (data, _) = try await session.data(for: request)
    return data
  }
}

/// 테스트·격리 모드가 쓴다. 어떤 요청이든 거절해서 실수로 밖에 나가지 못하게 한다. 요청의 주소를 싣지 않는다.
struct FeedFetchRefused: Error {}

struct RefusingFeedFetcher: FeedFetching {
  func data(for request: URLRequest) async throws -> Data {
    throw FeedFetchRefused()
  }
}
