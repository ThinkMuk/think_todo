import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 설정 화면의 "연결 확인"이 쓸 한 번짜리 호출. 키는 모두 "test-key"이고 네트워크는 가짜다.
@Suite struct SaraminCheckTests {
  private func check(_ reply: Result<Data, any Error>, key: String = "test-key") async -> (
    result: SaraminCheckResult, requests: [URLRequest]
  ) {
    let fetcher = FakeFeedFetcher()
    switch reply {
    case .success(let data): await fetcher.reply(SaraminAPI.endpoint, data: data)
    case .failure(let error): await fetcher.fail(SaraminAPI.endpoint, with: error)
    }
    let result = await SaraminCheck.run(key: key, fetcher: fetcher, now: feedNow)
    return (result, await fetcher.requests)
  }

  @Test func connectedWhenTheListComesBack() async {
    let body = FeedFixtures.saraminBody([FeedFixtures.saraminJob(1, opens: feedNow.timeIntervalSince1970)])

    let outcome = await check(.success(body))

    #expect(outcome.result == .connected)
    #expect(outcome.requests.count == 1)
  }

  @Test func connectedEvenWhenThereIsNoPosting() async {
    #expect(await check(.success(FeedFixtures.saraminBody([]))).result == .connected)
  }

  @Test func asksForOnlyOnePosting() async throws {
    let outcome = await check(.success(FeedFixtures.saraminBody([])))

    let query = try #require(outcome.requests.first?.url?.query)
    #expect(query.contains("&count=1&"))
    #expect(query.hasPrefix("access-key=test-key&"))
  }

  @Test func badKeyCodes() async {
    #expect(await check(.success(FeedFixtures.saraminError(code: 1))).result == .badKey)
    #expect(await check(.success(FeedFixtures.saraminError(code: 2))).result == .badKey)
  }

  @Test func quotaCode() async {
    #expect(await check(.success(FeedFixtures.saraminError(code: 4))).result == .quotaExceeded)
  }

  @Test func otherCodesGarbageAndTransportErrorsAreFailed() async {
    #expect(await check(.success(FeedFixtures.saraminError(code: 9))).result == .failed)
    #expect(await check(.success(Data("<html>점검 중</html>".utf8))).result == .failed)
    #expect(await check(.failure(URLError(.notConnectedToInternet))).result == .failed)
    #expect(await check(.failure(URLError(.timedOut))).result == .failed)
  }

  @Test func blankKeyIsBadKeyWithoutAnyRequest() async {
    for key in ["", "   ", "\n"] {
      let outcome = await check(.success(FeedFixtures.saraminBody([])), key: key)

      #expect(outcome.result == .badKey)
      #expect(outcome.requests.isEmpty)
    }
  }

  @Test func keyIsTrimmedBeforeTheRequest() async throws {
    let outcome = await check(.success(FeedFixtures.saraminBody([])), key: "  test-key\n")

    let query = try #require(outcome.requests.first?.url?.query)
    #expect(query.hasPrefix("access-key=test-key&"))
  }

  @Test func resultCarriesNoKeyEvenWhenTheErrorDoes() async {
    let leaking = URL(string: "https://oapi.saramin.co.kr/job-search?access-key=test-key")!
    let error = URLError(.notConnectedToInternet, userInfo: [NSURLErrorFailingURLErrorKey: leaking])

    let outcome = await check(.failure(error))

    #expect(outcome.result == .failed)
    #expect(!String(describing: outcome.result).contains("test-key"))
    #expect(!String(reflecting: outcome.result).contains("test-key"))
  }
}
