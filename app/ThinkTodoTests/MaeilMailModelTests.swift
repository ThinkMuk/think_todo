import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@MainActor
@Suite struct MaeilMailModelTests {
  private let today = CalendarDate(year: 2026, month: 12, day: 2)
  private var tomorrow: CalendarDate { today.adding(days: 1) }
  private let stale = MaeilMailModel.staleInterval

  // MARK: 도우미

  private func bodyText(_ track: MaeilTrack, _ number: Int) -> String {
    FeedFixtures.maeilBody("\(track.label) 답변 \(number)")
  }

  private func blocks(_ track: MaeilTrack, _ number: Int) -> [MaeilBlock] {
    MaeilMail.parseBody(bodyText(track, number))
  }

  private func question(_ track: MaeilTrack, on day: CalendarDate) -> MaeilQuestion {
    FeedFixtures.question(track, count: 5, on: day)
  }

  private func questions(_ track: MaeilTrack) -> [MaeilQuestion] {
    MaeilMail.parseTOC(FeedFixtures.maeilTOC(track, count: 5), track: track)
  }

  /// 목차와 본문 5건을 주소에 맞춰 둔다.
  private func serve(_ fetcher: FakeFeedFetcher, _ track: MaeilTrack) async {
    await fetcher.reply(track.tocURL, text: FeedFixtures.maeilTOC(track, count: 5))
    for number in 1...5 { await fetcher.reply(track.contentURL(number: number), text: bodyText(track, number)) }
  }

  private func makeModel(
    _ fetcher: FakeFeedFetcher, _ folder: FeedTestFolder, defaults: UserDefaults? = nil
  ) -> MaeilMailModel {
    MaeilMailModel(fetcher: fetcher, cache: folder.cache, defaults: defaults ?? throwawayDefaults(), today: today)
  }

  private func cacheTOC(_ folder: FeedTestFolder, _ track: MaeilTrack, at savedAt: Date) {
    folder.cache.save(questions(track), as: FeedCache.Name.maeilTOC(track), at: savedAt)
  }

  private func cacheBody(_ folder: FeedTestFolder, _ track: MaeilTrack, number: Int, at savedAt: Date) {
    folder.cache.save(blocks(track, number), as: FeedCache.Name.maeilBody(track, number: number), at: savedAt)
  }

  // MARK: 시작

  @Test func startsOnBackendWithNothingToShow() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()
    let model = makeModel(fetcher, folder)

    #expect(model.track == .backend)
    #expect(model.question == nil)
    #expect(model.blocks.isEmpty)
    #expect(model.status == .loading)
    #expect(await fetcher.requests.isEmpty)
  }

  @Test func initShowsCachedQuestionAndBodyWithoutAnyRequest() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let number = question(.backend, on: today).number
    cacheTOC(folder, .backend, at: feedNow)
    cacheBody(folder, .backend, number: number, at: feedNow)
    let fetcher = FakeFeedFetcher()

    let model = makeModel(fetcher, folder)

    #expect(model.question == question(.backend, on: today))
    #expect(model.blocks == blocks(.backend, number))
    #expect(model.status == .loaded)
    #expect(await fetcher.requests.isEmpty)
  }

  @Test func initWithOnlyTheTOCCachedHasTheQuestionButWaitsForTheBody() {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    cacheTOC(folder, .backend, at: feedNow)

    let model = makeModel(FakeFeedFetcher(), folder)

    #expect(model.question == question(.backend, on: today))
    #expect(model.blocks.isEmpty)
    #expect(model.status == .loading)
  }

  @Test func trackIsRememberedInTheGivenDefaults() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .frontend)
    let defaults = throwawayDefaults()
    let first = makeModel(fetcher, folder, defaults: defaults)

    await first.select(.frontend, today: today, now: feedNow)
    let second = makeModel(fetcher, folder, defaults: defaults)

    #expect(second.track == .frontend)
    #expect(makeModel(fetcher, folder, defaults: throwawayDefaults()).track == .backend)
  }

  @Test func unknownRememberedTrackFallsBackToBackend() {
    let defaults = throwawayDefaults()
    defaults.set("elixir", forKey: MaeilMailModel.trackDefaultsKey)

    #expect(makeModel(FakeFeedFetcher(), FeedTestFolder(), defaults: defaults).track == .backend)
  }

  @Test func initReadsTheCacheOfTheRememberedTrack() {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    cacheTOC(folder, .backend, at: feedNow)
    cacheTOC(folder, .frontend, at: feedNow)
    let defaults = throwawayDefaults()
    defaults.set(MaeilTrack.frontend.rawValue, forKey: MaeilMailModel.trackDefaultsKey)

    let model = makeModel(FakeFeedFetcher(), folder, defaults: defaults)

    #expect(model.question == question(.frontend, on: today))
  }

  // MARK: 새로 받기

  @Test func refreshFetchesTOCThenTodaysBodyAndSavesBoth() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    let model = makeModel(fetcher, folder)
    let todays = question(.backend, on: today)

    await model.refresh(today: today, now: feedNow)

    #expect(model.status == .loaded)
    #expect(model.question == todays)
    #expect(model.blocks == blocks(.backend, todays.number))
    #expect(model.toc.fetchedAt == feedNow)
    #expect(model.answer.fetchedAt == feedNow)
    #expect(model.toc.isLoading == false)
    #expect(model.answer.isLoading == false)
    #expect(await fetcher.requests.count == 2)
    #expect(await fetcher.requestCount(for: MaeilTrack.backend.tocURL) == 1)
    #expect(await fetcher.requestCount(for: MaeilTrack.backend.contentURL(number: todays.number)) == 1)
    #expect(folder.fileNames() == [
      FeedCache.Name.maeilBody(.backend, number: todays.number), FeedCache.Name.maeilTOC(.backend),
    ].sorted())

    let toc: (value: [MaeilQuestion], savedAt: Date)? = folder.cache.load(FeedCache.Name.maeilTOC(.backend))
    #expect(try #require(toc).value == questions(.backend))
    let body: (value: [MaeilBlock], savedAt: Date)? = folder.cache.load(
      FeedCache.Name.maeilBody(.backend, number: todays.number))
    #expect(try #require(body).value == blocks(.backend, todays.number))
  }

  @Test func cachedValuesStayVisibleWhileRefreshing() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let number = question(.backend, on: today).number
    cacheTOC(folder, .backend, at: feedNow.addingTimeInterval(-3600))
    cacheBody(folder, .backend, number: number, at: feedNow.addingTimeInterval(-3600))
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    await fetcher.hold(MaeilTrack.backend.tocURL)
    let model = makeModel(fetcher, folder)

    let task = Task { await model.refresh(today: today, now: feedNow) }
    #expect(await fetcher.waitForRequests(1))

    #expect(model.status == .loaded)
    #expect(model.toc.isLoading)
    #expect(model.blocks == blocks(.backend, number))

    await fetcher.release(MaeilTrack.backend.tocURL)
    await task.value
    #expect(model.toc.isLoading == false)
    #expect(model.answer.fetchedAt == feedNow)
  }

  @Test func noCacheWhileRefreshingIsLoading() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    await fetcher.hold(MaeilTrack.backend.tocURL)
    let model = makeModel(fetcher, folder)

    let task = Task { await model.refresh(today: today, now: feedNow) }
    #expect(await fetcher.waitForRequests(1))
    #expect(model.status == .loading)

    await fetcher.release(MaeilTrack.backend.tocURL)
    await task.value
    #expect(model.status == .loaded)
  }

  @Test func tocFailureWithoutCacheIsFailed() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()
    await fetcher.fail(MaeilTrack.backend.tocURL, with: URLError(.notConnectedToInternet))
    let model = makeModel(fetcher, folder)

    await model.refresh(today: today, now: feedNow)

    #expect(model.status == .failed)
    #expect(model.question == nil)
    #expect(folder.fileNames().isEmpty)
  }

  @Test func tocFailureWithCacheKeepsQuestionAndBodyAsStaleFailed() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let number = question(.backend, on: today).number
    cacheTOC(folder, .backend, at: feedNow.addingTimeInterval(-7200))
    cacheBody(folder, .backend, number: number, at: feedNow.addingTimeInterval(-7200))
    let fetcher = FakeFeedFetcher()
    await fetcher.fail(MaeilTrack.backend.tocURL, with: URLError(.timedOut))
    let model = makeModel(fetcher, folder)

    await model.refresh(today: today, now: feedNow)

    #expect(model.status == .staleFailed)
    #expect(model.question == question(.backend, on: today))
    #expect(model.blocks == blocks(.backend, number))
    #expect(model.toc.fetchedAt == feedNow.addingTimeInterval(-7200))
  }

  @Test func bodyFailureWithoutCacheIsFailedButKeepsTheQuestion() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    let todays = question(.backend, on: today)
    await fetcher.fail(MaeilTrack.backend.contentURL(number: todays.number), with: URLError(.timedOut))
    let model = makeModel(fetcher, folder)

    await model.refresh(today: today, now: feedNow)

    #expect(model.status == .failed)
    #expect(model.question == todays)
    #expect(model.blocks.isEmpty)
    // 목차는 받았으니 저장했다.
    #expect(folder.fileNames() == [FeedCache.Name.maeilTOC(.backend)])
  }

  @Test func bodyFailureWithCachedBodyIsStaleFailed() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let todays = question(.backend, on: today)
    cacheBody(folder, .backend, number: todays.number, at: feedNow.addingTimeInterval(-7200))
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    await fetcher.fail(MaeilTrack.backend.contentURL(number: todays.number), with: URLError(.timedOut))
    let model = makeModel(fetcher, folder)

    await model.refresh(today: today, now: feedNow)

    #expect(model.status == .staleFailed)
    #expect(model.blocks == blocks(.backend, todays.number))
  }

  @Test func emptyTOCCountsAsFailureAndKeepsTheCache() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    cacheTOC(folder, .backend, at: feedNow.addingTimeInterval(-7200))
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(MaeilTrack.backend.tocURL, text: "# 목차\n\n준비 중입니다.\n")
    let model = makeModel(fetcher, folder)

    await model.refresh(today: today, now: feedNow)

    #expect(model.toc.refreshFailed)
    #expect(model.question == question(.backend, on: today))
    let cached: (value: [MaeilQuestion], savedAt: Date)? = folder.cache.load(FeedCache.Name.maeilTOC(.backend))
    #expect(try #require(cached).value == questions(.backend))
  }

  @Test func notFoundTextAndEmptyBodyAreFailuresNotCached() async {
    for text in ["404: Not Found", "", "  \n"] {
      let folder = FeedTestFolder()
      defer { folder.remove() }
      let fetcher = FakeFeedFetcher()
      await serve(fetcher, .backend)
      let todays = question(.backend, on: today)
      await fetcher.reply(MaeilTrack.backend.contentURL(number: todays.number), text: text)
      let model = makeModel(fetcher, folder)

      await model.refresh(today: today, now: feedNow)

      #expect(model.status == .failed, "본문 \(text.debugDescription)")
      #expect(model.blocks.isEmpty)
      #expect(folder.fileNames() == [FeedCache.Name.maeilTOC(.backend)])
    }
  }

  @Test func httpErrorTextsAreFailuresNotCached() async {
    for text in ["429: Too Many Requests", "500: Internal Server Error", "  403: Forbidden\n"] {
      let folder = FeedTestFolder()
      defer { folder.remove() }
      let fetcher = FakeFeedFetcher()
      await serve(fetcher, .backend)
      let todays = question(.backend, on: today)
      await fetcher.reply(MaeilTrack.backend.contentURL(number: todays.number), text: text)
      let model = makeModel(fetcher, folder)

      await model.refresh(today: today, now: feedNow)

      #expect(model.status == .failed, "본문 \(text.debugDescription)")
      #expect(model.blocks.isEmpty)
      #expect(folder.fileNames() == [FeedCache.Name.maeilTOC(.backend)])
    }
  }

  @Test func httpErrorTextAsTheTOCKeepsTheCachedOne() async throws {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    cacheTOC(folder, .backend, at: feedNow.addingTimeInterval(-7200))
    let fetcher = FakeFeedFetcher()
    await fetcher.reply(MaeilTrack.backend.tocURL, text: "429: Too Many Requests")
    let model = makeModel(fetcher, folder)

    await model.refresh(today: today, now: feedNow)

    #expect(model.toc.refreshFailed)
    #expect(model.toc.fetchedAt == feedNow.addingTimeInterval(-7200))
    let cached: (value: [MaeilQuestion], savedAt: Date)? = folder.cache.load(FeedCache.Name.maeilTOC(.backend))
    #expect(try #require(cached).value == questions(.backend))
  }

  /// 상태 코드 꼴로 시작해도 길면 오류 글이 아니라 본문이다.
  @Test func longBodyThatStartsLikeAStatusCodeIsStillABody() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    let todays = question(.backend, on: today)
    let text = "200: " + String(repeating: "정상 응답을 설명하는 긴 문장입니다. ", count: 8)
    await fetcher.reply(MaeilTrack.backend.contentURL(number: todays.number), text: text)
    let model = makeModel(fetcher, folder)

    await model.refresh(today: today, now: feedNow)

    #expect(model.status == .loaded)
    #expect(model.blocks.isEmpty == false)
  }

  @Test func newDayShowsAnotherQuestionAndKeepsEarlierBodyFiles() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    let model = makeModel(fetcher, folder)
    let first = question(.backend, on: today)
    let second = question(.backend, on: tomorrow)
    #expect(first != second)

    await model.refresh(today: today, now: feedNow)
    await model.refresh(today: tomorrow, now: feedNow.addingTimeInterval(86_400))

    #expect(model.question == second)
    #expect(model.blocks == blocks(.backend, second.number))
    #expect(
      folder.fileNames().contains(FeedCache.Name.maeilBody(.backend, number: first.number)))
    #expect(
      folder.fileNames().contains(FeedCache.Name.maeilBody(.backend, number: second.number)))
  }

  // MARK: 갈래 바꾸기

  @Test func selectingATrackShowsItsCacheFirstThenFetches() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let number = question(.frontend, on: today).number
    cacheTOC(folder, .frontend, at: feedNow.addingTimeInterval(-3600))
    cacheBody(folder, .frontend, number: number, at: feedNow.addingTimeInterval(-3600))
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    await serve(fetcher, .frontend)
    await fetcher.hold(MaeilTrack.frontend.tocURL)
    let model = makeModel(fetcher, folder)

    let task = Task { await model.select(.frontend, today: today, now: feedNow) }
    #expect(await fetcher.waitForRequests(1))

    // 요청이 끝나기 전에 이미 새 갈래의 캐시가 보인다.
    #expect(model.track == .frontend)
    #expect(model.question == question(.frontend, on: today))
    #expect(model.blocks == blocks(.frontend, number))
    #expect(model.status == .loaded)

    await fetcher.release(MaeilTrack.frontend.tocURL)
    await task.value
    #expect(model.answer.fetchedAt == feedNow)
  }

  @Test func selectingATrackWithoutCacheClearsTheOldTrackAndLoads() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    await serve(fetcher, .frontend)
    let model = makeModel(fetcher, folder)
    await model.refresh(today: today, now: feedNow)
    await fetcher.hold(MaeilTrack.frontend.tocURL)

    let task = Task { await model.select(.frontend, today: today, now: feedNow) }
    #expect(await fetcher.waitForRequests(3))

    // 다른 갈래의 질문을 그대로 두지 않는다.
    #expect(model.question == nil)
    #expect(model.blocks.isEmpty)
    #expect(model.status == .loading)

    await fetcher.release(MaeilTrack.frontend.tocURL)
    await task.value
    #expect(model.question == question(.frontend, on: today))
    #expect(model.status == .loaded)
  }

  @Test func selectingATrackSavesItInDefaults() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .frontend)
    let defaults = throwawayDefaults()
    let model = makeModel(fetcher, folder, defaults: defaults)

    await model.select(.frontend, today: today, now: feedNow)

    #expect(defaults.string(forKey: MaeilMailModel.trackDefaultsKey) == "frontend")
    #expect(
      folder.fileNames().contains(FeedCache.Name.maeilTOC(.frontend)))
  }

  @Test func selectingTheCurrentTrackDoesNothing() async {
    let folder = FeedTestFolder()
    let fetcher = FakeFeedFetcher()
    let model = makeModel(fetcher, folder)

    await model.select(.backend, today: today, now: feedNow)

    #expect(await fetcher.requests.isEmpty)
  }

  @Test func lateAnswerOfThePreviousTrackDoesNotOverwriteTheNewOne() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    await serve(fetcher, .frontend)
    await fetcher.hold(MaeilTrack.backend.tocURL)
    let model = makeModel(fetcher, folder)

    let late = Task { await model.refresh(today: today, now: feedNow) }
    #expect(await fetcher.waitForRequests(1))
    await model.select(.frontend, today: today, now: feedNow)
    await fetcher.release(MaeilTrack.backend.tocURL)
    await late.value

    let todays = question(.frontend, on: today)
    #expect(model.track == .frontend)
    #expect(model.question == todays)
    #expect(model.blocks == blocks(.frontend, todays.number))
    #expect(model.status == .loaded)
    #expect(model.toc.isLoading == false)
    #expect(model.answer.isLoading == false)
  }

  // MARK: 30분

  @Test func refreshIfStaleFetchesWhenNothingWasEverFetched() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    let model = makeModel(fetcher, folder)

    await model.refreshIfStale(today: today, now: feedNow)

    #expect(model.status == .loaded)
    #expect(await fetcher.requests.count == 2)
  }

  @Test func refreshIfStaleWaitsMoreThanThirtyMinutes() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let number = question(.backend, on: today).number
    cacheTOC(folder, .backend, at: feedNow)
    cacheBody(folder, .backend, number: number, at: feedNow)
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    let model = makeModel(fetcher, folder)
    #expect(stale == 30 * 60)

    await model.refreshIfStale(today: today, now: feedNow.addingTimeInterval(stale))
    #expect(await fetcher.requests.isEmpty)

    await model.refreshIfStale(today: today, now: feedNow.addingTimeInterval(stale + 1))
    #expect(await fetcher.requests.count == 2)
    #expect(model.toc.fetchedAt == feedNow.addingTimeInterval(stale + 1))
  }

  @Test func refreshIfStaleFetchesWhenTodaysBodyIsMissingEvenIfTOCIsFresh() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    cacheTOC(folder, .backend, at: feedNow)
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    let model = makeModel(fetcher, folder)

    await model.refreshIfStale(today: today, now: feedNow.addingTimeInterval(60))

    #expect(model.status == .loaded)
    #expect(await fetcher.requests.isEmpty == false)
  }

  @Test func refreshIfStaleOnANewDayShowsTheCachedBodyOfThatDayWithoutRequest() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let next = question(.backend, on: tomorrow)
    cacheTOC(folder, .backend, at: feedNow)
    cacheBody(folder, .backend, number: next.number, at: feedNow)
    let fetcher = FakeFeedFetcher()
    let model = makeModel(fetcher, folder)
    #expect(model.question == question(.backend, on: today))

    await model.refreshIfStale(today: tomorrow, now: feedNow.addingTimeInterval(60))

    #expect(model.question == next)
    #expect(model.blocks == blocks(.backend, next.number))
    #expect(await fetcher.requests.isEmpty)
  }

  /// 목차는 신선하고(30분 안) 그날의 답변만 없다. 날이 바뀌면 질문을 고르고 그 답변을 받는다.
  @Test func refreshIfStaleOnANewDayFetchesThatDaysBodyEvenIfTOCIsFresh() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let first = question(.backend, on: today)
    let next = question(.backend, on: tomorrow)
    cacheTOC(folder, .backend, at: feedNow)
    cacheBody(folder, .backend, number: first.number, at: feedNow)
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    let model = makeModel(fetcher, folder)
    #expect(model.question == first)

    await model.refreshIfStale(today: tomorrow, now: feedNow.addingTimeInterval(60))

    #expect(model.question == next)
    #expect(model.blocks == blocks(.backend, next.number))
    #expect(model.status == .loaded)
    #expect(await fetcher.requestCount(for: MaeilTrack.backend.contentURL(number: next.number)) == 1)
  }

  @Test func refreshIfStaleWhileLoadingDoesNotSendAgain() async {
    let folder = FeedTestFolder()
    defer { folder.remove() }
    let fetcher = FakeFeedFetcher()
    await serve(fetcher, .backend)
    await fetcher.hold(MaeilTrack.backend.tocURL)
    let model = makeModel(fetcher, folder)

    let first = Task { await model.refresh(today: today, now: feedNow) }
    #expect(await fetcher.waitForRequests(1))
    await model.refreshIfStale(today: today, now: feedNow.addingTimeInterval(stale + 1))
    #expect(await fetcher.requests.count == 1)

    await fetcher.release(MaeilTrack.backend.tocURL)
    await first.value
  }
}
