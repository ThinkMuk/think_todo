import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 키체인 저장소는 만들지 않는다(실제 키체인 금지). 종류만 `is`로 비교한다.
@MainActor
@Suite struct FeedDependenciesTests {
  private func refuses(_ fetcher: any FeedFetching) async -> Bool {
    do {
      _ = try await fetcher.data(from: URL(string: "https://example.com/x")!)
      return false
    } catch {
      return error is FeedFetchRefused
    }
  }

  @Test func testModeUsesRefusingFetcherAndInMemoryKey() async throws {
    let feeds = try AppEnvironment(mode: .test).feeds

    #expect(feeds.fetcher is RefusingFeedFetcher)
    #expect(await refuses(feeds.fetcher))
    #expect(feeds.saraminKeyStore is InMemoryAPIKeyStore)
    #expect(!(feeds.saraminKeyStore is KeychainAPIKeyStore))
  }

  @Test func isolatedModeUsesRefusingFetcherAndInMemoryKey() {
    let feeds = FeedDependencies.make(mode: .isolated, defaults: throwawayDefaults())

    #expect(feeds.fetcher is RefusingFeedFetcher)
    #expect(feeds.saraminKeyStore is InMemoryAPIKeyStore)
  }

  @Test func inMemoryModeUsesRealFetcherButNoKeychain() {
    let feeds = FeedDependencies.make(mode: .inMemory, defaults: throwawayDefaults())

    #expect(feeds.fetcher is URLSessionFeedFetcher)
    #expect(feeds.saraminKeyStore is InMemoryAPIKeyStore)
    #expect(feeds.cacheDirectory.path.hasPrefix(FileManager.default.temporaryDirectory.path))
  }

  @Test func testAndIsolatedCacheFoldersAreUniqueTempFoldersNotCreatedYet() {
    let first = FeedDependencies.make(mode: .test, defaults: throwawayDefaults())
    let second = FeedDependencies.make(mode: .isolated, defaults: throwawayDefaults())

    #expect(first.cacheDirectory != second.cacheDirectory)
    for feeds in [first, second] {
      #expect(feeds.cacheDirectory.path.hasPrefix(FileManager.default.temporaryDirectory.path))
      // 만드는 일은 처음 쓸 때 한다(만들 때 부작용이 없다).
      #expect(!FileManager.default.fileExists(atPath: feeds.cacheDirectory.path))
    }
  }

  @Test func environmentKeepsTheDefaultsItChose() throws {
    let defaults = throwawayDefaults()
    let environment = try AppEnvironment(mode: .test, defaults: defaults)

    #expect(environment.feeds.defaults === defaults)
  }

  @Test func environmentTakesInjectedFeedDependencies() throws {
    let injected = FeedDependencies(
      fetcher: FakeFeedFetcher(), saraminKeyStore: InMemoryAPIKeyStore("test-key"),
      cacheDirectory: FileManager.default.temporaryDirectory.appending(path: "ThinkTodoInjected"),
      defaults: throwawayDefaults())

    let environment = try AppEnvironment(mode: .test, feeds: injected)

    #expect(environment.feeds.fetcher is FakeFeedFetcher)
    #expect(environment.feeds.cacheDirectory == injected.cacheDirectory)
  }

  @Test func environmentDumpDoesNotShowFeedDependencies() throws {
    let environment = try AppEnvironment(mode: .test)
    var text = ""
    dump(environment, to: &text)
    #expect(!text.contains("feeds"))
    #expect(!text.contains("saraminKeyStore"))
  }
}
