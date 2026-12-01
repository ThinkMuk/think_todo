import Foundation
import Security
import Testing

@testable import ThinkTodo

/// 키체인 항목에 붙일 속성을 만드는 순수 함수만 검사한다. 실제 키체인은 읽지도 쓰지도 않는다(`load`, `save`를 부르지 않는다).
@Suite struct KeychainAPIKeyStoreTests {
  private let identity: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: "test.service",
    kSecAttrAccount as String: "test-account",
  ]
  private let data = Data(fakeAPIKey.utf8)
  private let thisDeviceOnly = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

  @Test func aNewItemCarriesTheValueTheIdentityAndTheAccessibility() {
    let attributes = KeychainAPIKeyStore.addAttributes(identity: identity, data: data, accessible: thisDeviceOnly)

    #expect(attributes[kSecValueData as String] as? Data == data)
    #expect(attributes[kSecAttrService as String] as? String == "test.service")
    #expect(attributes[kSecAttrAccount as String] as? String == "test-account")
    #expect(attributes[kSecAttrAccessible as String] as? String == thisDeviceOnly as String)
  }

  @Test func anUpdateCarriesTheAccessibilityToo() {
    // 예전 속성으로 만든 항목은 값만 갱신하면 그대로 남는다. 갱신에도 접근 가능 시점을 실어야 바뀐다.
    let attributes = KeychainAPIKeyStore.updateAttributes(data: data, accessible: thisDeviceOnly)

    #expect(attributes[kSecValueData as String] as? Data == data)
    #expect(attributes[kSecAttrAccessible as String] as? String == thisDeviceOnly as String)
  }

  @Test func withoutAnAccessibilityNeitherPathSetsOne() {
    let added = KeychainAPIKeyStore.addAttributes(identity: identity, data: data, accessible: nil)
    let updated = KeychainAPIKeyStore.updateAttributes(data: data, accessible: nil)

    #expect(added[kSecAttrAccessible as String] == nil)
    #expect(updated[kSecAttrAccessible as String] == nil)
    #expect(added[kSecValueData as String] as? Data == data)
    #expect(updated[kSecValueData as String] as? Data == data)
  }

  @Test func theAccessibilityIsThisDeviceOnlyOnIOSAndLeftAloneElsewhere() {
    #if os(iOS)
      #expect(KeychainAPIKeyStore.accessibility as String? == thisDeviceOnly as String)
    #else
      #expect(KeychainAPIKeyStore.accessibility == nil)
    #endif
  }
}
