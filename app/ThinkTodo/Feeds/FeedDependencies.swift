import Foundation
import ThinkTodoCore

/// 읽을거리·채용 화면이 쓰는 바깥 의존: 가져오기, 사람인 키 보관소, 캐시 폴더, 설정 묶음(매일메일 갈래 기억).
/// `AppEnvironment`가 모드에 맞게 한 번 조립한다. 폴더는 만들지 않는다(`FeedCache`가 처음 쓸 때 만든다).
struct FeedDependencies {
  let fetcher: any FeedFetching
  let saraminKeyStore: any APIKeyStore
  let cacheDirectory: URL
  let defaults: UserDefaults

  /// 테스트·격리 모드는 밖으로 나가지 않는 가져오기와 메모리 키 보관소를 쓰고, 폴더는 실행마다 새 임시 폴더다.
  static func make(mode: AppEnvironment.Mode, defaults: UserDefaults) -> FeedDependencies {
    switch mode {
    case .persistent:
      let caches =
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        ?? FileManager.default.temporaryDirectory
      return FeedDependencies(
        fetcher: URLSessionFeedFetcher(),
        saraminKeyStore: KeychainAPIKeyStore(service: "com.thinkmuk.thinktodo.saramin", account: "access-key"),
        cacheDirectory: caches.appending(path: "feeds", directoryHint: .isDirectory), defaults: defaults)
    case .inMemory:
      return FeedDependencies(
        fetcher: URLSessionFeedFetcher(), saraminKeyStore: InMemoryAPIKeyStore(),
        cacheDirectory: temporaryFolder(), defaults: defaults)
    case .isolated, .test:
      return FeedDependencies(
        fetcher: RefusingFeedFetcher(), saraminKeyStore: InMemoryAPIKeyStore(),
        cacheDirectory: temporaryFolder(), defaults: defaults)
    }
  }

  private static func temporaryFolder() -> URL {
    FileManager.default.temporaryDirectory
      .appending(path: "ThinkTodoFeeds-\(UUID().uuidString)", directoryHint: .isDirectory)
  }
}
