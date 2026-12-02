import Foundation
import Observation
import ThinkTodoCore

/// 매일메일의 오늘 질문과 답변. 목차(질문 목록)를 받아 오늘의 질문을 고르고, 그 질문의 본문을 받는다.
/// 갈래(백엔드·프론트엔드)마다 캐시가 따로고, 고른 갈래는 설정 묶음에 기억한다. 시작할 때는 캐시만 읽는다.
@MainActor @Observable
final class MaeilMailModel {
  /// 고른 갈래를 기억하는 설정 키. 값은 갈래의 원문 글자(`backend`·`frontend`)다.
  static let trackDefaultsKey = "maeilTrack"
  /// 목차를 받은 지 이만큼(30분) 넘으면 `refreshIfStale`이 다시 받는다.
  static let staleInterval: TimeInterval = 30 * 60

  private(set) var track: MaeilTrack
  private(set) var toc = FeedState<[MaeilQuestion]>()
  private(set) var answer = FeedState<[MaeilBlock]>()
  /// 오늘의 질문. 목차가 없으면 nil.
  private(set) var question: MaeilQuestion?

  var blocks: [MaeilBlock] { answer.value ?? [] }

  /// 카드가 보이는 모습. 질문이 없으면 목차의 상태를, 있으면 답변의 상태를 따른다.
  /// 답변이 있어도 목차를 새로 받지 못했으면 `staleFailed`로 알린다.
  var status: FeedStatus {
    guard question != nil else { return toc.value == nil ? toc.status : .empty }
    let status = answer.status
    return status == .loaded && toc.refreshFailed ? .staleFailed : status
  }

  private let fetcher: any FeedFetching
  private let cache: FeedCache
  private let defaults: UserDefaults
  /// 갈래를 바꿀 때마다 오른다. 앞 갈래의 늦은 응답이 새 갈래의 상태를 덮지 못하게 한다.
  @ObservationIgnored private var generation = 0

  init(fetcher: any FeedFetching, cache: FeedCache, defaults: UserDefaults, today: CalendarDate) {
    self.fetcher = fetcher
    self.cache = cache
    self.defaults = defaults
    track =
      defaults.string(forKey: Self.trackDefaultsKey).flatMap(MaeilTrack.init(rawValue:)) ?? .backend
    loadCache(today: today)
  }

  /// 목차를 받고, 오늘의 질문을 고르고, 그 본문을 받는다. 이미 받는 중이면 아무것도 하지 않는다.
  /// 목차를 못 받아도 지난 목차의 질문이 있으면 그 본문은 시도한다.
  func refresh(today: CalendarDate, now: Date) async {
    guard !toc.isLoading, !answer.isLoading else { return }
    let generation = generation
    let track = track

    toc.isLoading = true
    let questions = await Self.fetchTOC(track, using: fetcher)
    guard generation == self.generation else { return }
    toc.isLoading = false
    guard !Task.isCancelled else { return }

    if let questions {
      toc.value = questions
      toc.fetchedAt = now
      toc.refreshFailed = false
      cache.save(questions, as: FeedCache.Name.maeilTOC(track), at: now)
    } else {
      toc.refreshFailed = true
    }
    adoptQuestion(today: today)
    guard let question else { return }

    answer.isLoading = true
    let blocks = await Self.fetchBody(track, question: question, using: fetcher)
    guard generation == self.generation else { return }
    answer.isLoading = false
    guard !Task.isCancelled else { return }

    if let blocks {
      answer.value = blocks
      answer.fetchedAt = now
      answer.refreshFailed = false
      cache.save(blocks, as: FeedCache.Name.maeilBody(track, number: question.number), at: now)
    } else {
      answer.refreshFailed = true
    }
  }

  /// 목차가 30분을 넘게 묵었거나 오늘의 답변이 아직 없을 때만 받는다. 날이 바뀌었으면 먼저 그날의 질문을 고른다.
  func refreshIfStale(today: CalendarDate, now: Date) async {
    guard !toc.isLoading, !answer.isLoading else { return }
    adoptQuestion(today: today)
    guard toc.isStale(now: now, after: Self.staleInterval) || answer.value == nil else { return }
    await refresh(today: today, now: now)
  }

  /// 갈래를 바꾼다. 같은 갈래면 아무것도 하지 않는다. 새 갈래의 캐시를 먼저 보이고 이어서 새로 받는다.
  func select(_ newTrack: MaeilTrack, today: CalendarDate, now: Date) async {
    guard newTrack != track else { return }
    generation += 1
    track = newTrack
    defaults.set(newTrack.rawValue, forKey: Self.trackDefaultsKey)
    loadCache(today: today)
    await refresh(today: today, now: now)
  }

  /// 지금 갈래의 캐시로 목차·질문·답변을 갈아 끼운다(캐시가 없으면 비운다).
  private func loadCache(today: CalendarDate) {
    toc = FeedState()
    answer = FeedState()
    question = nil
    if let cached: (value: [MaeilQuestion], savedAt: Date) = cache.load(FeedCache.Name.maeilTOC(track)) {
      toc.value = cached.value
      toc.fetchedAt = cached.savedAt
    }
    adoptQuestion(today: today)
  }

  /// 목차에서 `today`의 질문을 고른다. 질문이 바뀌면 답변을 그 질문의 캐시로 바꾼다(없으면 비운다).
  private func adoptQuestion(today: CalendarDate) {
    let next = toc.value.flatMap { MaeilMail.todaysQuestion(in: $0, on: today) }
    guard next != question else { return }
    question = next
    answer = FeedState()
    guard let next,
      let cached: (value: [MaeilBlock], savedAt: Date) = cache.load(
        FeedCache.Name.maeilBody(track, number: next.number))
    else { return }
    answer.value = cached.value
    answer.fetchedAt = cached.savedAt
  }

  /// 목차 받기와 해석. 못 받거나 질문이 하나도 없으면 nil(오류는 이유를 담지 않고 버린다).
  private nonisolated static func fetchTOC(
    _ track: MaeilTrack, using fetcher: any FeedFetching
  ) async -> [MaeilQuestion]? {
    guard let data = try? await fetcher.data(from: track.tocURL) else { return nil }
    let text = String(decoding: data, as: UTF8.self)
    guard !isHTTPErrorText(text) else { return nil }
    let questions = MaeilMail.parseTOC(text, track: track)
    return questions.isEmpty ? nil : questions
  }

  /// 본문 받기와 해석. 못 받았거나 빈 글, 원문 저장소의 오류 글자("404: Not Found", "429: Too Many Requests" 등)면 nil.
  /// 가져오기는 상태 코드를 보지 않아서, 없는 파일이나 한도에 걸린 요청이 이 글자로 오는 것을 여기서 거른다.
  private nonisolated static func fetchBody(
    _ track: MaeilTrack, question: MaeilQuestion, using fetcher: any FeedFetching
  ) async -> [MaeilBlock]? {
    guard let data = try? await fetcher.data(from: track.contentURL(number: question.number)) else { return nil }
    let text = String(decoding: data, as: UTF8.self)
    guard !isHTTPErrorText(text) else { return nil }
    let blocks = MaeilMail.parseBody(text)
    return blocks.isEmpty ? nil : blocks
  }

  /// 원문 저장소(raw 주소)가 오류를 본문 대신 "<세 자리 코드>: <이유>" 한 줄로 돌려준 글인지.
  /// 짧은 글(100자 이하)만 본다: 실제 글이 우연히 "200: "으로 시작해도 길면 본문이다.
  private nonisolated static func isHTTPErrorText(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count <= 100 else { return false }
    return trimmed.range(of: #"^\d{3}: "#, options: .regularExpression) != nil
  }
}
