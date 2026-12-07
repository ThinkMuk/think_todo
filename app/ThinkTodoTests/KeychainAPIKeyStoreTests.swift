import Foundation
import Security
import Testing
import os

@testable import ThinkTodo

/// 키체인 항목에 붙일 속성을 만드는 순수 함수와, 가짜 키체인(`FakeKeychain`)으로 예전 항목을 옮기는 규칙을 검사한다.
/// 실제 키체인은 읽지도 쓰지도 않는다(`load`, `save`는 `KeychainOperations`를 가짜로 바꿔 끼운 저장소로만 부른다).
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

  // MARK: - 앱 그룹(앱과 위젯이 키를 나눈다)

  private let sharedGroup = "group.test.shared"

  @Test func anIdentityWithoutAGroupLeavesTheGroupOut() {
    let query = KeychainAPIKeyStore.identity(service: "test.service", account: "test-account", accessGroup: nil)

    #expect(query[kSecAttrAccessGroup as String] == nil, "그룹을 정하지 않은 조회는 앱이 접근하는 모든 그룹을 훑는다(예전 동작)")
    #expect(query[kSecClass as String] as? String == kSecClassGenericPassword as String)
    #expect(query[kSecAttrService as String] as? String == "test.service")
    #expect(query[kSecAttrAccount as String] as? String == "test-account")
  }

  @Test func anIdentityWithAGroupNamesTheGroup() {
    let query = KeychainAPIKeyStore.identity(service: "test.service", account: "test-account", accessGroup: sharedGroup)

    #expect(query[kSecAttrAccessGroup as String] as? String == sharedGroup)
    #expect(query[kSecAttrService as String] as? String == "test.service")
    #expect(query[kSecAttrAccount as String] as? String == "test-account")
  }

  @Test func aNewSharedItemCarriesTheGroupAndTheAccessibility() {
    let shared = KeychainAPIKeyStore.identity(service: "test.service", account: "test-account", accessGroup: sharedGroup)

    let attributes = KeychainAPIKeyStore.addAttributes(identity: shared, data: data, accessible: thisDeviceOnly)

    #expect(attributes[kSecAttrAccessGroup as String] as? String == sharedGroup)
    #expect(attributes[kSecValueData as String] as? Data == data)
    #expect(attributes[kSecAttrAccessible as String] as? String == thisDeviceOnly as String)
  }

  @Test func theLegacyGroupIsTheOneTheOldItemReportedSoItCanBeDeletedByName() {
    // 그룹을 정하지 않은 삭제는 방금 옮긴 공유 항목까지 지운다. 예전 항목이 든 그룹을 읽어 그 그룹으로 지운다.
    let attributes: [String: Any] = [kSecAttrAccessGroup as String: "fake.legacy.group"]

    #expect(KeychainAPIKeyStore.legacyGroup(in: attributes, sharedGroup: sharedGroup) == "fake.legacy.group")
  }

  @Test func theLegacyGroupIsNilWhenItWouldDeleteTheSharedItem() {
    let inShared: [String: Any] = [kSecAttrAccessGroup as String: sharedGroup]
    let empty: [String: Any] = [kSecAttrAccessGroup as String: ""]
    let missing: [String: Any] = [:]
    let notAString: [String: Any] = [kSecAttrAccessGroup as String: 7]

    #expect(KeychainAPIKeyStore.legacyGroup(in: inShared, sharedGroup: sharedGroup) == nil)
    #expect(KeychainAPIKeyStore.legacyGroup(in: empty, sharedGroup: sharedGroup) == nil)
    #expect(KeychainAPIKeyStore.legacyGroup(in: missing, sharedGroup: sharedGroup) == nil)
    #expect(KeychainAPIKeyStore.legacyGroup(in: notAString, sharedGroup: sharedGroup) == nil)
  }

  @Test func theSharedGroupIsTheAppGroupWithoutATeamPrefixOnIOSAndNoneElsewhere() {
    #if os(iOS)
      #expect(KeychainAPIKeyStore.sharedAccessGroup == "group.com.thinkmuk.thinktodo")
      #expect(KeychainAPIKeyStore.sharedAccessGroup == SharedStoreLocation.iOSGroupID)
    #else
      #expect(KeychainAPIKeyStore.sharedAccessGroup == nil, "맥은 그룹 없이 예전 경로 그대로다")
    #endif
  }

  // MARK: - 예전 항목 옮기기(가짜 키체인)

  private func makeStore(
    _ keychain: FakeKeychain, group: String? = "group.test.shared", readOnly: Bool = false
  ) -> KeychainAPIKeyStore {
    KeychainAPIKeyStore(
      service: "test.service", account: "test-account", accessGroup: group, readOnly: readOnly,
      operations: keychain.operations)
  }

  @Test func aLegacyItemMovesToTheSharedGroupWhenTheSharedGroupHasNone() async {
    let keychain = FakeKeychain()
    keychain.seed(group: FakeKeychain.legacyGroup, key: fakeAPIKey)

    let key = await makeStore(keychain).load()

    #expect(key == fakeAPIKey)
    #expect(keychain.items.map(\.group) == ["group.test.shared"], "복사했고 예전 항목만 지웠다(공유 항목은 남는다)")
    #expect(keychain.items.first?.data == Data(fakeAPIKey.utf8))
    #expect(keychain.writes == ["add", "delete"])
  }

  @Test func aFailedCopyKeepsTheLegacyItemAndStillReturnsTheValue() async {
    let keychain = FakeKeychain()
    keychain.seed(group: FakeKeychain.legacyGroup, key: fakeAPIKey)
    keychain.forceAdd(errSecInteractionNotAllowed)

    let key = await makeStore(keychain).load()

    #expect(key == fakeAPIKey)
    #expect(keychain.items.map(\.group) == [FakeKeychain.legacyGroup], "복사가 실패하면 예전 항목을 지우지 않는다")
    #expect(keychain.writes == ["add"])
  }

  @Test func aDuplicateOnCopyCountsAsCopiedAndTheLegacyItemIsDeleted() async {
    let keychain = FakeKeychain()
    keychain.seed(group: FakeKeychain.legacyGroup, key: fakeAPIKey)
    keychain.forceAdd(errSecDuplicateItem)

    let key = await makeStore(keychain).load()

    #expect(key == fakeAPIKey)
    #expect(keychain.items.isEmpty, "다른 곳이 먼저 만든 공유 항목이 이미 있다고 본다: 예전 항목을 지운다")
    #expect(keychain.writes == ["add", "delete"])
  }

  @Test func aFailedLegacyDeleteStillReturnsTheValueAndKeepsTheSharedCopy() async {
    let keychain = FakeKeychain()
    keychain.seed(group: FakeKeychain.legacyGroup, key: fakeAPIKey)
    keychain.forceDelete(errSecAuthFailed)

    let key = await makeStore(keychain).load()

    #expect(key == fakeAPIKey)
    #expect(Set(keychain.items.map(\.group)) == [FakeKeychain.legacyGroup, "group.test.shared"])
  }

  @Test func aFailedSharedReadReturnsTheLegacyValueWithoutCopyingOrDeleting() async {
    // 공유 그룹을 읽지 못했다면 거기에 항목이 있는지 모른다. 옮기지 않고(이미 있는 항목과 겹친다) 지우지도 않는다.
    let keychain = FakeKeychain()
    keychain.seed(group: FakeKeychain.legacyGroup, key: fakeAPIKey)
    keychain.forceSharedRead(errSecInteractionNotAllowed)

    let key = await makeStore(keychain).load()

    #expect(key == fakeAPIKey, "업데이트 뒤에 앱이 이미 둔 키를 잃지 않는다")
    #expect(keychain.writes.isEmpty)
    #expect(keychain.items.map(\.group) == [FakeKeychain.legacyGroup])
  }

  @Test func aFailedSharedReadLeavesBothItemsAloneWhenTheSharedOneExists() async {
    let keychain = FakeKeychain()
    // 둘 다 같은 값이다(이미 옮긴 뒤 예전 항목 삭제만 못 한 상태). 그룹을 정하지 않은 조회는 어느 쪽이 먼저 잡혀도 같은 값을 본다.
    keychain.seed(group: "group.test.shared", key: fakeAPIKey)
    keychain.seed(group: FakeKeychain.legacyGroup, key: fakeAPIKey)
    keychain.forceSharedRead(errSecInteractionNotAllowed)

    let key = await makeStore(keychain).load()

    #expect(key == fakeAPIKey)
    #expect(keychain.writes.isEmpty, "공유 항목을 덮어쓰거나 예전 항목만 지우지 않는다")
    #expect(keychain.items.count == 2)
  }

  @Test func aSharedItemIsReturnedWithoutLookingAtTheLegacyOne() async {
    let keychain = FakeKeychain()
    keychain.seed(group: "group.test.shared", key: fakeAPIKey)
    keychain.seed(group: FakeKeychain.legacyGroup, key: otherFakeAPIKey)

    let key = await makeStore(keychain).load()

    #expect(key == fakeAPIKey)
    #expect(keychain.writes.isEmpty)
    #expect(keychain.items.count == 2)
  }

  @Test func aReadOnlyStoreNeverWrites() async {
    let keychain = FakeKeychain()
    keychain.seed(group: FakeKeychain.legacyGroup, key: fakeAPIKey)
    let widget = makeStore(keychain, readOnly: true)

    #expect(await widget.load() == nil, "위젯은 예전 항목을 옮기지도 읽지도 않는다")
    keychain.forceSharedRead(errSecInteractionNotAllowed)
    #expect(await widget.load() == nil)
    await widget.save(otherFakeAPIKey)
    await widget.save(nil)

    #expect(keychain.writes.isEmpty)
    #expect(keychain.items.map(\.group) == [FakeKeychain.legacyGroup])
  }

  @Test func aReadOnlyStoreStillReadsTheSharedItem() async {
    let keychain = FakeKeychain()
    keychain.seed(group: "group.test.shared", key: fakeAPIKey)

    #expect(await makeStore(keychain, readOnly: true).load() == fakeAPIKey)
    #expect(keychain.writes.isEmpty)
  }

  @Test func withoutAGroupNothingIsMigratedOrWritten() async {
    // 맥(그룹 없음)의 경로는 예전 그대로다.
    let keychain = FakeKeychain()
    let mac = makeStore(keychain, group: nil)

    #expect(await mac.load() == nil)

    keychain.seed(group: FakeKeychain.legacyGroup, key: fakeAPIKey)
    #expect(await mac.load() == fakeAPIKey)

    keychain.forceUngroupedRead(errSecInteractionNotAllowed)
    #expect(await mac.load() == nil, "읽기가 실패해도 다른 곳을 뒤지지 않는다")
    #expect(keychain.writes.isEmpty)
  }

  @Test func savingWritesToTheSharedGroup() async {
    let keychain = FakeKeychain()

    await makeStore(keychain).save("  \(fakeAPIKey)  ")

    #expect(keychain.writes == ["update", "add"], "있으면 갱신하고 없으면 넣는다")
    #expect(keychain.items.map(\.group) == ["group.test.shared"])
    #expect(keychain.items.first?.data == Data(fakeAPIKey.utf8), "앞뒤 공백은 뗀다")
  }

  @Test func savingNothingDeletesTheSharedAndTheLegacyItem() async {
    let keychain = FakeKeychain()
    keychain.seed(group: "group.test.shared", key: fakeAPIKey)
    keychain.seed(group: FakeKeychain.legacyGroup, key: fakeAPIKey)

    await makeStore(keychain).save("   ")

    #expect(keychain.items.isEmpty)
  }
}

/// 메모리 안의 가짜 키체인. 그룹을 정한 조회는 그 그룹만, 정하지 않은 조회는 모든 그룹을 훑고(진짜 키체인처럼),
/// 그룹 없이 넣은 항목은 예전 그룹(`legacyGroup`)에 들어간다. 호출 종류와 순서(`writes`)를 남기고, 상태 코드를 강제할 수 있다.
private final class FakeKeychain: Sendable {
  static let legacyGroup = "fake.legacy.group"

  struct Item: Equatable, Sendable {
    let group: String
    var data: Data
  }

  struct State: Sendable {
    var items: [Item] = []
    var writes: [String] = []
    var sharedReadStatus: OSStatus?
    var ungroupedReadStatus: OSStatus?
    var addStatus: OSStatus?
    var deleteStatus: OSStatus?
  }

  private let state = OSAllocatedUnfairLock(initialState: State())

  var items: [Item] { state.withLock { $0.items } }
  /// 쓰기 호출(`add`, `update`, `delete`)을 부른 순서.
  var writes: [String] { state.withLock { $0.writes } }

  func seed(group: String, key: String) {
    state.withLock { $0.items.append(Item(group: group, data: Data(key.utf8))) }
  }

  /// 그룹을 정한 조회가 이 상태로 실패한다.
  func forceSharedRead(_ status: OSStatus) { state.withLock { $0.sharedReadStatus = status } }
  /// 그룹을 정하지 않은 조회가 이 상태로 실패한다.
  func forceUngroupedRead(_ status: OSStatus) { state.withLock { $0.ungroupedReadStatus = status } }
  func forceAdd(_ status: OSStatus) { state.withLock { $0.addStatus = status } }
  func forceDelete(_ status: OSStatus) { state.withLock { $0.deleteStatus = status } }

  private static func group(of attributes: [String: Any]) -> String? {
    attributes[kSecAttrAccessGroup as String] as? String
  }

  private static func matches(_ item: Item, _ query: [String: Any]) -> Bool {
    guard let group = group(of: query) else { return true }
    return item.group == group
  }

  var operations: KeychainOperations {
    KeychainOperations(
      copyMatching: { query in
        self.state.withLockUnchecked { (state: inout State) -> (status: OSStatus, result: Any?) in
          let group = Self.group(of: query)
          if group != nil, let forced = state.sharedReadStatus { return (forced, nil) }
          if group == nil, let forced = state.ungroupedReadStatus { return (forced, nil) }
          guard let item = state.items.first(where: { Self.matches($0, query) }) else { return (errSecItemNotFound, nil) }
          if query[kSecReturnAttributes as String] as? Bool == true {
            let attributes: [String: Any] = [kSecAttrAccessGroup as String: item.group, kSecValueData as String: item.data]
            return (errSecSuccess, attributes)
          }
          return (errSecSuccess, item.data)
        }
      },
      add: { attributes in
        self.state.withLockUnchecked { (state: inout State) -> OSStatus in
          state.writes.append("add")
          if let forced = state.addStatus { return forced }
          let group = Self.group(of: attributes) ?? Self.legacyGroup
          if state.items.contains(where: { $0.group == group }) { return errSecDuplicateItem }
          state.items.append(Item(group: group, data: attributes[kSecValueData as String] as? Data ?? Data()))
          return errSecSuccess
        }
      },
      update: { query, attributes in
        self.state.withLockUnchecked { (state: inout State) -> OSStatus in
          state.writes.append("update")
          guard let index = state.items.firstIndex(where: { Self.matches($0, query) }) else { return errSecItemNotFound }
          state.items[index].data = attributes[kSecValueData as String] as? Data ?? Data()
          return errSecSuccess
        }
      },
      delete: { query in
        self.state.withLockUnchecked { (state: inout State) -> OSStatus in
          state.writes.append("delete")
          if let forced = state.deleteStatus { return forced }
          let before = state.items.count
          state.items.removeAll { Self.matches($0, query) }
          return state.items.count < before ? errSecSuccess : errSecItemNotFound
        }
      })
  }
}
