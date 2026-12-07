import Foundation
import ThinkTodoCore

@testable import ThinkTodo

/// 주소별로 정해 둔 본문이나 오류를 돌려주고 요청을 기록하는 가짜. 네트워크에 나가지 않는다.
/// 주소는 질의 문자열을 뺀 꼴로 맞춘다(요청에는 질의까지 기록한다). `hold`한 주소는 `release`할 때까지 답을 미룬다.
/// 진행 중 상태와 응답이 뒤바뀌어 오는 순서를 확인하려고 쓴다.
actor FakeFeedFetcher: FeedFetching {
  private var replies: [String: Result<Data, any Error>] = [:]
  private var held: Set<String> = []
  private var waiting: [String: [CheckedContinuation<Void, Never>]] = [:]
  private(set) var requests: [URLRequest] = []

  nonisolated static func key(_ url: URL) -> String {
    guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
      return url.absoluteString
    }
    components.query = nil
    components.fragment = nil
    return components.string ?? url.absoluteString
  }

  func reply(_ url: URL, data: Data) { replies[Self.key(url)] = .success(data) }

  func reply(_ url: URL, text: String) { reply(url, data: Data(text.utf8)) }

  func fail(_ url: URL, with error: any Error) { replies[Self.key(url)] = .failure(error) }

  func hold(_ url: URL) { held.insert(Self.key(url)) }

  func release(_ url: URL) {
    let key = Self.key(url)
    held.remove(key)
    for continuation in waiting.removeValue(forKey: key) ?? [] { continuation.resume() }
  }

  /// 요청이 `count`건 이상 들어올 때까지 기다린다. 5초 안에 안 오면 false.
  func waitForRequests(_ count: Int) async -> Bool {
    for _ in 0..<1000 {
      if requests.count >= count { return true }
      try? await Task.sleep(for: .milliseconds(5))
    }
    return requests.count >= count
  }

  func requestCount(for url: URL) -> Int {
    requests.filter { $0.url.map(Self.key) == Self.key(url) }.count
  }

  func data(for request: URLRequest) async throws -> Data {
    requests.append(request)
    guard let url = request.url else { throw URLError(.badURL) }
    let key = Self.key(url)
    if held.contains(key) {
      await withCheckedContinuation { waiting[key, default: []].append($0) }
    }
    switch replies[key] {
    case .success(let data): return data
    case .failure(let error): throw error
    case nil: throw URLError(.fileDoesNotExist)
    }
  }
}

/// 테스트마다 따로 쓰는 임시 캐시 폴더. 주소만 정하고 만들지는 않는다(`FeedCache`가 처음 쓸 때 만든다).
struct FeedTestFolder {
  let url = FileManager.default.temporaryDirectory
    .appending(path: "ThinkTodoFeedTests-\(UUID().uuidString)", directoryHint: .isDirectory)

  var cache: FeedCache { FeedCache(directory: url) }

  func remove() { try? FileManager.default.removeItem(at: url) }

  func fileNames() -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []).sorted()
  }

  /// 폴더 안 모든 파일의 내용을 글자로 이은 것. 키가 새는지 볼 때 쓴다.
  func allText() -> String {
    fileNames().map { name in
      (try? Data(contentsOf: url.appending(path: name))).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }.joined(separator: "\n")
  }
}

/// 이 테스트만 쓰고 버리는 설정 묶음.
func throwawayDefaults() -> UserDefaults {
  UserDefaults(suiteName: "ThinkTodoFeedTests-\(UUID().uuidString)")!
}

/// 가짜 가져오기와 (기본은) 메모리 키 보관소, 임시 캐시 폴더, 버리는 설정 묶음으로 만든 가져오기 의존성. 네트워크·키체인에 닿지 않는다.
func testFeedDependencies(
  fetcher: any FeedFetching, keyStore: any APIKeyStore = InMemoryAPIKeyStore(), folder: FeedTestFolder = FeedTestFolder()
) -> FeedDependencies {
  FeedDependencies(
    fetcher: fetcher, saraminKeyStore: keyStore, cacheDirectory: folder.url, defaults: throwawayDefaults())
}

/// 해커뉴스 둘(101·102), 긱뉴스 하나(9001), 매일메일(두 갈래 모두 5건)을 주소별로 준비한다. 사람인은 준비하지 않는다(요청하면 실패한다).
func serveReadingFeeds(_ fetcher: FakeFeedFetcher) async {
  await fetcher.reply(HackerNewsFeed.topStoriesURL, data: FeedFixtures.hnTopStories([101, 102]))
  for id in [101, 102] { await fetcher.reply(FeedFixtures.hnURL(id), data: FeedFixtures.hnItem(id)) }
  await fetcher.reply(GeekNewsFeed.frontPageURL, data: FeedFixtures.geekFrontPage([9001]))
  for track in MaeilTrack.allCases {
    await fetcher.reply(track.tocURL, text: FeedFixtures.maeilTOC(track, count: 5))
    for number in 1...5 {
      await fetcher.reply(track.contentURL(number: number), text: FeedFixtures.maeilBody("예시 답변 \(number)"))
    }
  }
}

/// 테스트용 가짜 사람인 키. 어디에도 통하지 않는 값이다.
let fakeSaraminKey = "test-key-not-real"

/// 사람인 공고 아홉 건을 준비한다: 오늘 시작 넷, 어제 셋, 그제 둘. 처음 둘은 딱지(직무, 경력)가 둘 다 있고, 나머지는 딱지가 없거나 하나다.
/// 모두 지어낸 자료다. 목록은 `feedNow` 기준으로 묶인다.
func serveSaramin(_ fetcher: FakeFeedFetcher) async {
  let jobs: [[String: Any]] = (1...9).map { id in
    let daysAgo = id <= 4 ? 0.0 : (id <= 7 ? 1.0 : 2.0)
    return FeedFixtures.saraminJob(
      id, opens: feedKSTMidnight - daysAgo * 86_400 + Double(id) * 600,
      jobCode: id <= 5 ? "예시직무 \(id)" : nil, experience: id <= 2 || id == 6 ? "신입·경력" : nil)
  }
  await fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminBody(jobs))
}

/// 시각 기준. 2026-12-02 10:00 KST.
let feedNow = Date(timeIntervalSince1970: 1_796_173_200)
/// 2026-12-02 00:00 KST. 하루 = 86_400초.
let feedKSTMidnight = 1_796_137_200.0

/// 모두 지어낸 자료다(실제 글·회사·공고·매일메일 원문이 아니다).
enum FeedFixtures {
  // MARK: Hacker News

  static func hnTopStories(_ ids: [Int]) -> Data {
    Data("[\(ids.map(String.init).joined(separator: ","))]".utf8)
  }

  static func hnItem(_ id: Int, title: String? = nil) -> Data {
    let text = title ?? "예시 글 \(id)"
    return Data(
      """
      {"id":\(id),"type":"story","title":"\(text)","url":"https://example.com/hn/\(id)","score":\(id % 50),"descendants":\(id % 7),"time":1796000000}
      """.utf8)
  }

  static func hnURL(_ id: Int) -> URL { HackerNewsFeed.itemURL(id: id) }

  // MARK: GeekNews

  /// 첫 화면과 같은 꼴로 지어낸 글 줄. 점수가 모두 같아서 순서는 준 그대로다.
  static func geekFrontPage(_ topics: [Int]) -> Data {
    let rows = topics.map { topic in
      """
      <div class='topic_row' data-topic-state-id='\(topic)'><div class=topictitle>\
      <a href='topic?id=\(topic)' class='topic-title-link'><h2 class='topic-title-heading'>예시 소식 \(topic)</h2></a></div>\
      <div class='topicinfo'><span id='tp\(topic)'>5</span> points \
      <time datetime="2026-12-02T09:30:00+09:00">1시간전</time> | \
      <a href='topic?id=\(topic)&go=comments' data-topic-comment-count='2'>댓글 2개</a></div></div>
      """
    }
    return Data("<html><body><div class=\"topics\">\(rows.joined())</div></body></html>".utf8)
  }

  // MARK: 매일메일

  static func maeilTOC(_ track: MaeilTrack, count: Int) -> String {
    let prefix = track == .backend ? "be" : "fe"
    let lines = (1...count).map { "- [예시 \(track.label) 질문 \($0)](contents/\(prefix)-\($0).md)" }
    return "# 예시 목차\n\n" + lines.joined(separator: "\n") + "\n"
  }

  static func maeilBody(_ title: String) -> String {
    "## \(title)\n\n예시 답변 문단입니다.\n\n- 예시 항목 하나\n- 예시 항목 둘\n"
  }

  /// 목차 `count`건 가운데 `day`의 질문.
  static func question(_ track: MaeilTrack, count: Int, on day: CalendarDate) -> MaeilQuestion {
    MaeilMail.todaysQuestion(in: MaeilMail.parseTOC(maeilTOC(track, count: count), track: track), on: day)!
  }

  // MARK: 사람인

  /// 공고 하나. `opens`는 Unix 초. `jobCode`·`experience`를 주면 딱지 두 개가 보인다(지어낸 이름).
  static func saraminJob(_ id: Int, opens: Double, jobCode: String? = nil, experience: String? = nil) -> [String: Any] {
    var position: [String: Any] = ["title": "예시 공고 \(id)"]
    if let jobCode { position["job-code"] = ["code": "0", "name": jobCode] }
    if let experience { position["experience-level"] = ["code": "0", "name": experience] }
    return [
      "id": String(id), "url": "https://example.com/jobs/\(id)?utm_source=job-search-api",
      "company": ["detail": ["name": "예시기업 \(id)", "href": "https://example.com/c/\(id)"]],
      "position": position,
      "opening-timestamp": String(Int(opens)), "expiration-timestamp": "1797000000",
      "close-type": ["code": "1", "name": "예시"],
    ]
  }

  static func saraminBody(_ jobs: [[String: Any]]) -> Data {
    let object: [String: Any] = ["jobs": ["count": jobs.count, "start": 0, "total": jobs.count, "job": jobs]]
    return (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
  }

  static func saraminError(code: Int) -> Data {
    (try? JSONSerialization.data(withJSONObject: ["code": code, "message": "예시 메시지"])) ?? Data()
  }
}
