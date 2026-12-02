import Foundation
import ThinkTodoCore

/// 마지막으로 받은 목록을 파일로 둔다. 파일 이름은 고정 문자열이고, 안에는 값과 저장 시각만 있다(주소·키 없음).
/// 읽기와 쓰기가 어긋나도(폴더 없음, 깨진 파일, 다른 모양, 쓰기 실패) 아무것도 알리지 않는다. 읽기는 nil이 된다.
struct FeedCache: Sendable {
  let directory: URL

  init(directory: URL) {
    self.directory = directory
  }

  enum Name {
    static let hackerNews = "hackernews.json"
    static let geekNews = "geeknews.json"
    static let saramin = "saramin.json"

    static func maeilTOC(_ track: MaeilTrack) -> String { "maeil-\(track.rawValue)-toc.json" }

    static func maeilBody(_ track: MaeilTrack, number: Int) -> String { "maeil-\(track.rawValue)-\(number).json" }
  }

  func load<T: Decodable>(_ name: String) -> (value: T, savedAt: Date)? {
    guard let data = try? Data(contentsOf: directory.appending(path: name)),
      let stamped = try? JSONDecoder().decode(FeedCacheEnvelope<T>.self, from: data)
    else { return nil }
    return (stamped.value, stamped.savedAt)
  }

  /// 폴더는 처음 쓸 때 만든다. 실패하면 그냥 넘어간다.
  func save<T: Encodable>(_ value: T, as name: String, at savedAt: Date) {
    guard let data = try? JSONEncoder().encode(FeedCacheEnvelope(savedAt: savedAt, value: value)) else { return }
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      try data.write(to: directory.appending(path: name), options: .atomic)
    } catch {
      return
    }
  }
}

/// 파일에 실리는 꼴. 저장 시각이 값과 함께 다닌다.
private struct FeedCacheEnvelope<Value> {
  var savedAt: Date
  var value: Value
}

extension FeedCacheEnvelope: Encodable where Value: Encodable {}
extension FeedCacheEnvelope: Decodable where Value: Decodable {}
