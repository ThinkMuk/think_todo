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

/// 키가 출력에 섞이지 않게 한다. 기본 리플렉션은 저장 프로퍼티를 그대로 찍으므로 `dump(store)`가 키를 보인다.
/// 액터 격리 밖에서 읽을 수 있게 `nonisolated`로 두고, 보여 줄 것이 없어 자식은 비운다.
extension InMemoryAPIKeyStore: CustomReflectable {
  public nonisolated var customMirror: Mirror { Mirror(self, children: []) }
}
