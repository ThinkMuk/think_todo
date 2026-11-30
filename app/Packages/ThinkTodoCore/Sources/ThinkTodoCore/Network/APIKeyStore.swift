import Foundation

/// 서버 키를 보관하는 곳. 앱은 키체인 구현을 쓰고, 코어에는 메모리 구현만 있다.
/// `save(nil)`은 지운다. 키 값은 로그·오류 메시지에 남기지 않는다.
public protocol APIKeyStore: Sendable {
  func load() async -> String?
  func save(_ key: String?) async
}

public actor InMemoryAPIKeyStore: APIKeyStore {
  private var key: String?

  public init(_ key: String? = nil) {
    self.key = key
  }

  public func load() async -> String? { key }

  public func save(_ key: String?) async {
    self.key = key
  }
}
