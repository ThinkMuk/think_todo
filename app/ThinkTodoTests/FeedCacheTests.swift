import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@Suite struct FeedCacheTests {
  private let savedAt = Date(timeIntervalSince1970: 1_796_000_123.5)

  private func sampleItems() -> [FeedItem] {
    [
      FeedItem(
        id: "1", title: "예시 글 하나", url: URL(string: "https://example.com/a")!, score: 10, comments: 2,
        publishedAt: Date(timeIntervalSince1970: 1_796_000_000)),
      FeedItem(id: "2", title: "예시 글 둘", url: URL(string: "https://example.com/b")!),
    ]
  }

  @Test func roundTripKeepsValueAndSavedAt() throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }

    folder.cache.save(sampleItems(), as: FeedCache.Name.hackerNews, at: savedAt)
    let loaded: (value: [FeedItem], savedAt: Date)? = folder.cache.load(FeedCache.Name.hackerNews)

    let result = try #require(loaded)
    #expect(result.value == sampleItems())
    #expect(result.savedAt == savedAt)
  }

  @Test func missingFileLoadsNil() {
    let folder = FeedTestFolder()
    let loaded: (value: [FeedItem], savedAt: Date)? = folder.cache.load(FeedCache.Name.geekNews)
    #expect(loaded == nil)
  }

  @Test func initDoesNotCreateTheFolderButSaveDoes() {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let cache = folder.cache
    #expect(!FileManager.default.fileExists(atPath: folder.url.path))

    cache.save(sampleItems(), as: FeedCache.Name.geekNews, at: savedAt)
    #expect(folder.fileNames() == ["geeknews.json"])
  }

  @Test func corruptFileLoadsNil() throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
    try Data("이건 JSON이 아니다".utf8).write(to: folder.url.appending(path: FeedCache.Name.hackerNews))

    let loaded: (value: [FeedItem], savedAt: Date)? = folder.cache.load(FeedCache.Name.hackerNews)
    #expect(loaded == nil)
  }

  @Test func differentShapeLoadsNil() {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    folder.cache.save(sampleItems(), as: FeedCache.Name.hackerNews, at: savedAt)

    let loaded: (value: [MaeilQuestion], savedAt: Date)? = folder.cache.load(FeedCache.Name.hackerNews)
    #expect(loaded == nil)
  }

  @Test func saveOverwritesThePreviousValue() throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    folder.cache.save(sampleItems(), as: FeedCache.Name.hackerNews, at: savedAt)
    folder.cache.save([sampleItems()[1]], as: FeedCache.Name.hackerNews, at: savedAt.addingTimeInterval(60))

    let loaded: (value: [FeedItem], savedAt: Date)? = folder.cache.load(FeedCache.Name.hackerNews)
    let result = try #require(loaded)
    #expect(result.value.map(\.id) == ["2"])
    #expect(result.savedAt == savedAt.addingTimeInterval(60))
  }

  @Test func failedWriteIsSilent() throws {
    // 폴더 자리에 일반 파일이 있어서 폴더를 만들 수 없다. 던지지 않고, 읽으면 nil이다.
    let blocker = FileManager.default.temporaryDirectory.appending(path: "ThinkTodoFeedTests-\(UUID().uuidString)")
    try Data("파일".utf8).write(to: blocker)
    defer { try? FileManager.default.removeItem(at: blocker) }
    let cache = FeedCache(directory: blocker.appending(path: "feeds", directoryHint: .isDirectory))

    cache.save(sampleItems(), as: FeedCache.Name.hackerNews, at: savedAt)
    let loaded: (value: [FeedItem], savedAt: Date)? = cache.load(FeedCache.Name.hackerNews)
    #expect(loaded == nil)
  }

  @Test func fileNamesAreFixedStrings() {
    #expect(FeedCache.Name.hackerNews == "hackernews.json")
    #expect(FeedCache.Name.geekNews == "geeknews.json")
    #expect(FeedCache.Name.saramin == "saramin.json")
    #expect(FeedCache.Name.maeilTOC(.backend) == "maeil-backend-toc.json")
    #expect(FeedCache.Name.maeilTOC(.frontend) == "maeil-frontend-toc.json")
    #expect(FeedCache.Name.maeilBody(.backend, number: 12) == "maeil-backend-12.json")
    #expect(FeedCache.Name.maeilBody(.frontend, number: 7) == "maeil-frontend-7.json")
  }

  @Test func savedFilesHaveNoAddressOrKeyInNameOrContent() {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let cache = folder.cache
    cache.save(sampleItems(), as: FeedCache.Name.hackerNews, at: savedAt)
    cache.save([MaeilQuestion(number: 1, title: "예시 질문")], as: FeedCache.Name.maeilTOC(.backend), at: savedAt)
    cache.save([MaeilBlock.paragraph("예시 답변")], as: FeedCache.Name.maeilBody(.backend, number: 1), at: savedAt)
    cache.save([JobPosting](), as: FeedCache.Name.saramin, at: savedAt)

    #expect(
      folder.fileNames() == ["hackernews.json", "maeil-backend-1.json", "maeil-backend-toc.json", "saramin.json"])
    #expect(!folder.allText().contains("access-key"))
    #expect(!folder.allText().contains("saramin.co.kr"))
  }
}
