import Foundation
import Security
import ThinkTodoCore
import os

/// 서버 키를 키체인에 보관한다(`APIKeyStore`). 항목은 하나(service + account)다.
/// 키 값은 로그에 남기지 않고 OSStatus만 남긴다. 앞뒤 공백은 떼고, 빈 문자열은 지우는 것으로 본다.
/// iOS에서는 첫 잠금 해제 뒤부터 읽을 수 있고(백그라운드 동기화) 이 기기 밖으로 옮겨지지 않는다(백업, 다른 기기 복원).
/// 이 속성은 새로 넣을 때와 갱신할 때 모두 붙인다(예전 속성으로 만든 항목도 다음 저장에서 바뀐다).
/// 키체인 쓰기가 실패해도 이 타입은 알리지 않는다(`APIKeyStore.save`는 값을 돌려주지 않는다). 호출하는 쪽이 `load()`로 되읽는다.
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

    let updated = SecItemUpdate(
      identity as CFDictionary, Self.updateAttributes(data: data, accessible: Self.accessibility) as CFDictionary)
    if updated == errSecSuccess { return }
    guard updated == errSecItemNotFound else {
      Self.logger.error("키체인 갱신 실패: OSStatus \(updated)")
      return
    }
    let added = SecItemAdd(
      Self.addAttributes(identity: identity, data: data, accessible: Self.accessibility) as CFDictionary, nil)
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

  /// 항목에 붙이는 접근 가능 시점. iOS에서만 정한다.
  /// macOS의 파일 키체인에서 이 속성이 어떻게 듣는지는 실제 키체인 없이 확인하지 못해 그대로 둔다(예전과 같다).
  static var accessibility: CFString? {
    #if os(iOS)
      kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    #else
      nil
    #endif
  }

  /// 새 항목(`SecItemAdd`)의 속성: 항목을 가리키는 값, 키 값, 접근 가능 시점.
  static func addAttributes(identity: [String: Any], data: Data, accessible: CFString?) -> [String: Any] {
    var item = identity
    item[kSecValueData as String] = data
    if let accessible { item[kSecAttrAccessible as String] = accessible }
    return item
  }

  /// 있는 항목(`SecItemUpdate`)에 쓰는 속성: 키 값과 접근 가능 시점. 이전에 다른 속성으로 만든 항목도 이때 바뀐다.
  static func updateAttributes(data: Data, accessible: CFString?) -> [String: Any] {
    var attributes: [String: Any] = [kSecValueData as String: data]
    if let accessible { attributes[kSecAttrAccessible as String] = accessible }
    return attributes
  }
}
