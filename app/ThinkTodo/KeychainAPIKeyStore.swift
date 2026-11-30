import Foundation
import Security
import ThinkTodoCore
import os

/// 서버 키를 키체인에 보관한다(`APIKeyStore`). 항목은 하나(service + account)다.
/// 키 값은 로그에 남기지 않고 OSStatus만 남긴다. 앞뒤 공백은 떼고, 빈 문자열은 지우는 것으로 본다.
struct KeychainAPIKeyStore: APIKeyStore {
  private static let logger = Logger(subsystem: "com.thinkmuk.thinktodo", category: "Keychain")

  private let service: String
  private let account: String

  init(service: String = "com.thinkmuk.thinktodo.auth", account: String = "api-key") {
    self.service = service
    self.account = account
  }

  func load() async -> String? {
    var query = identity
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    switch status {
    case errSecSuccess:
      guard let data = result as? Data, let key = String(data: data, encoding: .utf8) else {
        Self.logger.error("키체인 항목을 읽을 수 없다(형식이 맞지 않음)")
        return nil
      }
      return key
    case errSecItemNotFound:
      return nil
    default:
      Self.logger.error("키체인 읽기 실패: OSStatus \(status)")
      return nil
    }
  }

  /// `nil`이나 빈 문자열이면 지운다.
  func save(_ key: String?) async {
    guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
      let status = SecItemDelete(identity as CFDictionary)
      if status != errSecSuccess && status != errSecItemNotFound {
        Self.logger.error("키체인 삭제 실패: OSStatus \(status)")
      }
      return
    }
    let data = Data(key.utf8)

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
