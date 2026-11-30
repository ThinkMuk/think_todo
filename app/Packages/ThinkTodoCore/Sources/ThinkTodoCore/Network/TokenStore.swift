import Foundation

/// 로그인·리프레시 응답(계약 5장)과 같은 모양이다. `accessExpiresAt`은 계약 1장의 시각 형식이다.
public struct Tokens: Codable, Equatable, Sendable {
  public let accessToken: String
  public let refreshToken: String
  public let accessExpiresAt: Date

  public init(accessToken: String, refreshToken: String, accessExpiresAt: Date) {
    self.accessToken = accessToken
    self.refreshToken = refreshToken
    self.accessExpiresAt = accessExpiresAt
  }
}

// 토큰 값이 print·로그·테스트 실패 메시지에 섞여 나오지 않게 한다.
extension Tokens: CustomStringConvertible, CustomDebugStringConvertible {
  public var description: String { "Tokens(<redacted>)" }
  public var debugDescription: String { description }
}

/// 토큰을 보관하는 곳. 앱은 키체인 구현(`KeychainTokenStore`, Task A1)을 쓰고, 코어에는 메모리 구현만 있다.
/// `save(nil)`은 지운다.
public protocol TokenStore: Sendable {
  func load() async -> Tokens?
  func save(_ tokens: Tokens?) async
}

public actor InMemoryTokenStore: TokenStore {
  private var tokens: Tokens?

  public init(_ tokens: Tokens? = nil) {
    self.tokens = tokens
  }

  public func load() async -> Tokens? { tokens }

  public func save(_ tokens: Tokens?) async {
    self.tokens = tokens
  }
}
