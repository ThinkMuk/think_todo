import Foundation

/// 바깥 출처에서 본문을 가져오는 한 번. 앱은 `URLSession` 구현을, 테스트는 정해 둔 본문을 돌려주는 가짜를 넣는다.
/// 사람인이 `Accept` 헤더를 받아야 해서 주소가 아니라 요청을 받는다. 가져오지 못하면 던진다.
public protocol FeedFetching: Sendable {
  func data(for request: URLRequest) async throws -> Data
}

extension FeedFetching {
  /// 주소 하나를 GET으로 가져온다.
  public func data(from url: URL) async throws -> Data {
    try await data(for: URLRequest(url: url))
  }
}

/// 읽을거리 목록의 한 줄(Hacker News·GeekNews). 점수와 댓글 수는 출처에 있을 때만 채운다.
public struct FeedItem: Codable, Equatable, Sendable, Identifiable {
  public var id: String
  public var title: String
  /// 누르면 여는 주소. 해석하는 쪽이 http/https만 넣는다(`FeedLink.openable`).
  public var url: URL
  public var score: Int?
  public var comments: Int?
  public var publishedAt: Date?

  public init(
    id: String, title: String, url: URL, score: Int? = nil, comments: Int? = nil, publishedAt: Date? = nil
  ) {
    self.id = id
    self.title = title
    self.url = url
    self.score = score
    self.comments = comments
    self.publishedAt = publishedAt
  }
}

/// 받은 본문이 기대한 모양이 아니다. 어느 줄이 왜 틀렸는지는 담지 않는다(본문 조각이 로그에 남지 않게).
public enum FeedParseError: Error, Equatable, Sendable {
  case malformed
}
