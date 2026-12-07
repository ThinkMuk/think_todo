import Foundation
import Security
import ThinkTodoCore
import os

/// 서버 키를 키체인에 보관한다(`APIKeyStore`). 항목은 하나(service + account)다.
/// 키 값은 로그에 남기지 않고 OSStatus만 남긴다. 앞뒤 공백은 떼고, 빈 문자열은 지우는 것으로 본다.
/// iOS에서는 첫 잠금 해제 뒤부터 읽을 수 있고(백그라운드 동기화) 이 기기 밖으로 옮겨지지 않는다(백업, 다른 기기 복원).
/// 이 속성은 새로 넣을 때와 갱신할 때 모두 붙인다(예전 속성으로 만든 항목도 다음 저장에서 바뀐다).
/// 키체인 쓰기가 실패해도 이 타입은 알리지 않는다(`APIKeyStore.save`는 값을 돌려주지 않는다). 호출하는 쪽이 `load()`로 되읽는다.
///
/// `accessGroup`을 주면 항목을 그 그룹에 둔다. iOS의 동기화 키는 앱 그룹 ID(`SharedStoreLocation.appGroupID`)에 둬서 위젯 확장도 읽는다
/// (앱 그룹은 keychain access group으로도 쓰여서 `keychain-access-groups` entitlement가 따로 필요 없다).
/// 그룹 없이 만든 예전 항목은 앱이 읽을 때, 공유 그룹에 항목이 없다고 확인된 경우에만(`errSecItemNotFound`) 그룹으로 옮긴다
/// (`readOnly`가 아닐 때). 공유 그룹을 읽는 데 실패한 경우는 항목이 있는지 모르므로 예전 항목의 값만 돌려주고 복사도 삭제도 하지 않는다.
/// 위젯은 `readOnly`로 읽기만 한다.
struct KeychainAPIKeyStore: APIKeyStore {
  private static let logger = Logger(subsystem: "com.thinkmuk.thinktodo", category: "Keychain")

  private let service: String
  private let account: String
  private let accessGroup: String?
  private let readOnly: Bool
  private let operations: KeychainOperations

  /// - Parameters:
  ///   - accessGroup: 항목을 둘 keychain access group. nil이면 그룹을 정하지 않는다(예전 동작, 사람인 키와 맥).
  ///   - readOnly: true면 읽기만 한다. 예전 항목을 옮기지도, 쓰거나 지우지도 않는다(위젯 확장).
  ///   - operations: 키체인 호출. 기본은 진짜 `SecItem*`이고, 테스트가 가짜로 바꿔 끼운다.
  init(
    service: String = "com.thinkmuk.thinktodo.auth", account: String = "api-key", accessGroup: String? = nil,
    readOnly: Bool = false, operations: KeychainOperations = .system
  ) {
    self.service = service
    self.account = account
    self.accessGroup = accessGroup
    self.readOnly = readOnly
    self.operations = operations
  }

  /// 서버 동기화 키를 두는 저장소. iOS는 앱 그룹에 둬서 앱과 위젯이 같은 키를 본다. 맥은 그룹 없이 예전 그대로다.
  static func syncKey(readOnly: Bool = false) -> KeychainAPIKeyStore {
    KeychainAPIKeyStore(accessGroup: sharedAccessGroup, readOnly: readOnly)
  }

  /// 앱과 위젯이 키를 나누는 keychain access group. iOS는 앱 그룹 ID(팀 접두사 없는 `group.` 문자열)고, 맥은 쓰지 않는다.
  static var sharedAccessGroup: String? {
    #if os(iOS)
      SharedStoreLocation.appGroupID
    #else
      nil
    #endif
  }

  func load() async -> String? {
    switch readKey(matching: identity) {
    case .found(let key):
      return key
    case .notFound:
      // 공유 그룹에 항목이 없다고 확인됐을 때만 예전 항목을 옮긴다.
      guard accessGroup != nil, !readOnly, let legacy = readLegacyItem() else { return nil }
      migrate(legacy)
      return legacy.key
    case .failed:
      // 공유 그룹을 읽지 못했다(권한 문제 등). 항목이 있는지 모르니 옮기거나 지우지 않는다(이미 있는 공유 항목을 덮거나 예전 항목만 잃을 수 있다).
      // 값만 돌려준다: 업데이트 뒤에 앱이 이미 둔 키를 잃지 않게 한다.
      guard accessGroup != nil, !readOnly else { return nil }
      return readLegacyItem()?.key
    }
  }

  /// `nil`이나 빈 문자열이면 지운다.
  func save(_ key: String?) async {
    guard !readOnly else { return }
    guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else {
      deleteAll()
      return
    }
    let data = Data(key.utf8)

    let updated = operations.update(identity, Self.updateAttributes(data: data, accessible: Self.accessibility))
    if updated == errSecSuccess { return }
    guard updated == errSecItemNotFound else {
      Self.logger.error("키체인 갱신 실패: OSStatus \(updated)")
      return
    }
    let added = operations.add(Self.addAttributes(identity: identity, data: data, accessible: Self.accessibility))
    if added != errSecSuccess {
      Self.logger.error("키체인 저장 실패: OSStatus \(added)")
    }
  }

  private var identity: [String: Any] {
    Self.identity(service: service, account: account, accessGroup: accessGroup)
  }

  private enum ReadResult {
    case found(String)
    case notFound
    case failed
  }

  private func readKey(matching identity: [String: Any]) -> ReadResult {
    var query = identity
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    let (status, result) = operations.copyMatching(query)
    switch status {
    case errSecSuccess:
      guard let data = result as? Data, let key = String(data: data, encoding: .utf8) else {
        Self.logger.error("키체인 항목을 읽을 수 없다(형식이 맞지 않음)")
        return .failed
      }
      return .found(key)
    case errSecItemNotFound:
      return .notFound
    default:
      Self.logger.error("키체인 읽기 실패: OSStatus \(status)")
      return .failed
    }
  }

  /// 그룹 없이 만든 예전 항목.
  private struct LegacyItem {
    let key: String
    let data: Data
    /// 항목의 속성(그 항목이 든 그룹을 담는다).
    let attributes: [String: Any]
  }

  /// 그룹 없이 만든 예전 항목을 읽는다(읽기만 한다). 없거나 읽을 수 없으면 nil.
  private func readLegacyItem() -> LegacyItem? {
    var query = Self.identity(service: service, account: account, accessGroup: nil)
    query[kSecReturnAttributes as String] = true
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    let (status, result) = operations.copyMatching(query)
    guard status == errSecSuccess, let item = result as? [String: Any],
      let data = item[kSecValueData as String] as? Data, let key = String(data: data, encoding: .utf8)
    else {
      if status != errSecItemNotFound && status != errSecSuccess {
        Self.logger.error("예전 키체인 항목 읽기 실패: OSStatus \(status)")
      }
      return nil
    }
    return LegacyItem(key: key, data: data, attributes: item)
  }

  /// 예전 항목을 공유 그룹으로 옮긴다. 복사가 성공했을 때만(이미 있어도 성공이다) 예전 항목을 지운다. 복사가 실패하면 예전 항목을 남겨 둔다.
  private func migrate(_ legacy: LegacyItem) {
    let added = operations.add(Self.addAttributes(identity: identity, data: legacy.data, accessible: Self.accessibility))
    guard added == errSecSuccess || added == errSecDuplicateItem else {
      Self.logger.error("키체인 항목을 공유 그룹으로 옮기지 못했다: OSStatus \(added)")
      return
    }
    // 그룹을 정하지 않은 삭제는 앱이 접근하는 모든 그룹을 훑어서 방금 만든 공유 항목까지 지운다.
    // 그래서 예전 항목이 실제로 든 그룹을 읽어 그 그룹을 정해 지운다(그 그룹 문자열은 팀 접두사를 담으니 로그에 남기지 않는다).
    if let legacyGroup = Self.legacyGroup(in: legacy.attributes, sharedGroup: accessGroup) {
      let deleted = operations.delete(Self.identity(service: service, account: account, accessGroup: legacyGroup))
      if deleted != errSecSuccess && deleted != errSecItemNotFound {
        Self.logger.error("예전 키체인 항목 삭제 실패: OSStatus \(deleted)")
      }
    }
  }

  /// 공유 항목과 예전 항목을 모두 지운다(키를 지울 때). 그룹을 정하지 않은 삭제가 예전 항목을 맡는다.
  private func deleteAll() {
    var identities = [Self.identity(service: service, account: account, accessGroup: nil)]
    if accessGroup != nil { identities.insert(identity, at: 0) }
    for identity in identities {
      let status = operations.delete(identity)
      if status != errSecSuccess && status != errSecItemNotFound {
        Self.logger.error("키체인 삭제 실패: OSStatus \(status)")
      }
    }
  }

  /// 항목을 가리키는 값. `accessGroup`이 있으면 그 그룹 안의 항목만, 없으면 앱이 접근하는 모든 그룹의 항목을 가리킨다.
  static func identity(service: String, account: String, accessGroup: String?) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
    return query
  }

  /// 예전 항목의 속성에서 그 항목이 든 그룹을 꺼낸다. 비었거나 공유 그룹과 같으면 nil(그 항목을 지우면 공유 항목이 지워진다).
  static func legacyGroup(in attributes: [String: Any], sharedGroup: String?) -> String? {
    guard let group = attributes[kSecAttrAccessGroup as String] as? String, !group.isEmpty, group != sharedGroup else {
      return nil
    }
    return group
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

/// 키체인 호출 넷(`SecItem*`). 기본(`system`)은 진짜 키체인을 부른다. 테스트가 가짜로 바꿔 끼워 복사 실패, 중복, 읽기 실패를 만든다.
struct KeychainOperations: Sendable {
  var copyMatching: @Sendable (_ query: [String: Any]) -> (status: OSStatus, result: Any?)
  var add: @Sendable (_ attributes: [String: Any]) -> OSStatus
  var update: @Sendable (_ query: [String: Any], _ attributes: [String: Any]) -> OSStatus
  var delete: @Sendable (_ query: [String: Any]) -> OSStatus

  static let system = KeychainOperations(
    copyMatching: { query in
      var result: CFTypeRef?
      let status = SecItemCopyMatching(query as CFDictionary, &result)
      return (status, result)
    },
    add: { SecItemAdd($0 as CFDictionary, nil) },
    update: { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) },
    delete: { SecItemDelete($0 as CFDictionary) })
}
