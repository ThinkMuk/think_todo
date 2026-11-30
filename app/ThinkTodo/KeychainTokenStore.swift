import Foundation
import Security
import ThinkTodoCore
import os

/// 로그인 토큰을 키체인에 보관한다(`TokenStore`). 항목은 하나(service + account)다.
/// 토큰 값은 로그에 남기지 않고 OSStatus만 남긴다.
struct KeychainTokenStore: TokenStore {
  private static let logger = Logger(subsystem: "com.thinkmuk.thinktodo", category: "Keychain")

  private let service: String
  private let account: String

  init(service: String = "com.thinkmuk.thinktodo.auth", account: String = "tokens") {
    self.service = service
    self.account = account
  }

  func load() async -> Tokens? {
    var query = identity
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    switch status {
    case errSecSuccess:
      guard let data = result as? Data, let tokens = try? JSONDecoder().decode(Tokens.self, from: data) else {
        Self.logger.error("키체인 항목을 읽을 수 없다(형식이 맞지 않음)")
        return nil
      }
      return tokens
    case errSecItemNotFound:
      return nil
    default:
      Self.logger.error("키체인 읽기 실패: OSStatus \(status)")
      return nil
    }
  }

  /// `nil`이면 지운다.
  func save(_ tokens: Tokens?) async {
    guard let tokens else {
      let status = SecItemDelete(identity as CFDictionary)
      if status != errSecSuccess && status != errSecItemNotFound {
        Self.logger.error("키체인 삭제 실패: OSStatus \(status)")
      }
      return
    }
    guard let data = try? JSONEncoder().encode(tokens) else { return }

    let updated = SecItemUpdate(identity as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    if updated == errSecSuccess { return }
    guard updated == errSecItemNotFound else {
      Self.logger.error("키체인 갱신 실패: OSStatus \(updated)")
      return
    }
    var item = identity
    item[kSecValueData as String] = data
    #if os(iOS)
      item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    #endif
    let added = SecItemAdd(item as CFDictionary, nil)
    if added != errSecSuccess {
      Self.logger.error("키체인 저장 실패: OSStatus \(added)")
    }
  }

  private var identity: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
  }
}
