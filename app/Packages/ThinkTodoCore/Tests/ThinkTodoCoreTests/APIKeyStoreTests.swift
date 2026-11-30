import Testing

@testable import ThinkTodoCore

@Suite struct APIKeyStoreTests {
  /// 진짜 키가 아니다.
  private let testKey = "test-key-not-a-real-secret"

  @Test func theInMemoryStoreSavesLoadsAndClearsTheKey() async {
    let store = InMemoryAPIKeyStore()
    #expect(await store.load() == nil)

    await store.save(testKey)
    #expect(await store.load() == testKey)

    await store.save(nil)
    #expect(await store.load() == nil)
  }

  @Test func theKeyIsNeverPartOfTheInMemoryStoresOutput() {
    // 기본 리플렉션은 저장 프로퍼티를 그대로 찍는다. `dump`나 디버거 출력으로 키가 새지 않아야 한다.
    let store = InMemoryAPIKeyStore(testKey)
    var dumped = ""
    dump(store, to: &dumped)
    #expect(!dumped.contains(testKey))
    #expect(!String(describing: store).contains(testKey))
    #expect(!String(reflecting: store).contains(testKey))
  }
}
