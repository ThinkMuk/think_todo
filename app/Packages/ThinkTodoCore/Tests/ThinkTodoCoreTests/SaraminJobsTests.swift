import Foundation
import Testing

@testable import ThinkTodoCore

// 고정 자료는 사람인 응답과 같은 꼴로 지어낸 것이다(실제 회사·공고가 아니다). 키는 가짜 값만 쓴다.
// 시각은 한국 시간(KST) 기준 날짜를 기기 시간대와 무관하게 확인하려고 Unix 초로 적었다.
//   2026-12-02 00:00 KST = 1_796_137_200, 10:00 KST = 1_796_173_200 (하루 = 86_400)
private let kstMidnightToday = 1_796_137_200.0
private let day = 86_400.0
private let nowAt10 = Date(timeIntervalSince1970: 1_796_173_200)  // 2026-12-02 10:00 KST

private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

private func jsonData(_ object: Any) -> Data {
  (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
}

/// 공고 한 건. 인자에 `nil`을 주면 그 필드를 빼서 모자란 공고를 만든다.
private func job(
  id: Any? = "90001", url: Any? = "https://example.com/jobs/90001?utm_source=job-search-api",
  company: Any? = "예시기업", title: Any? = "예시 공고 제목",
  jobCode: Any? = "백엔드/서버개발,웹개발", experience: Any? = "경력 3년↑",
  opening: Any? = "1796137200", closeCode: Any? = "1", expiration: Any? = "1797000000"
) -> [String: Any] {
  var position: [String: Any] = [:]
  if let title { position["title"] = title }
  if let jobCode { position["job-code"] = ["code": "84", "name": jobCode] }
  if let experience { position["experience-level"] = ["code": "2", "name": experience] }

  var object: [String: Any] = ["active": 1, "position": position]
  if let id { object["id"] = id }
  if let url { object["url"] = url }
  if let company { object["company"] = ["detail": ["name": company, "href": "https://example.com/c/1"]] }
  if let opening { object["opening-timestamp"] = opening }
  if let expiration { object["expiration-timestamp"] = expiration }
  if let closeCode { object["close-type"] = ["code": closeCode, "name": "예시"] }
  return object
}

private func body(_ jobs: [[String: Any]], count: Any? = nil, total: Any? = nil) -> Data {
  jsonData(["jobs": ["count": count ?? jobs.count, "start": 0, "total": total ?? jobs.count, "job": jobs]])
}

private func posting(
  _ id: String, opens: TimeInterval, closing: JobClosing = .onHire
) -> JobPosting {
  JobPosting(
    id: id, company: "예시기업 \(id)", title: "예시 공고 \(id)", jobCode: nil, experience: nil,
    opensAt: at(opens), closing: closing, url: URL(string: "https://example.com/jobs/\(id)")!)
}

// MARK: - 요청

@Suite struct SaraminRequestTests {
  private func query(_ request: URLRequest) -> String? {
    request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.percentEncodedQuery
  }

  @Test func queryIsHandBuiltInTheDocumentedOrder() throws {
    // 2026-12-01 00:30 KST → 14일 전 0시 KST = 2026-11-17 00:00 KST = 1_794_841_200
    let request = SaraminAPI.request(accessKey: "test-key", now: at(1_796_052_600))

    #expect(
      query(request)
        == "access-key=test-key&job_mid_cd=2&sr=directhire&published_min=1794841200&sort=pd&count=100&start=0&stock=kospi+kosdaq"
    )
    #expect(
      request.url?.absoluteString
        == "https://oapi.saramin.co.kr/job-search?access-key=test-key&job_mid_cd=2&sr=directhire&published_min=1794841200&sort=pd&count=100&start=0&stock=kospi+kosdaq"
    )
    #expect(request.httpMethod == "GET")
    #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
    #expect(SaraminAPI.endpoint.absoluteString == "https://oapi.saramin.co.kr/job-search")
  }

  @Test func plusInStockIsKeptAndTheKeyIsPercentEncoded() throws {
    let request = SaraminAPI.request(accessKey: "test+key/a=b&c d", now: at(1_796_052_600))
    let text = try #require(query(request))

    #expect(text.hasPrefix("access-key=test%2Bkey%2Fa%3Db%26c%20d&job_mid_cd=2&"))
    #expect(text.hasSuffix("&stock=kospi+kosdaq"))
    #expect(!text.contains("kospi%2B"))
    // 키 안의 구분 글자가 다른 파라미터를 만들지 않는다.
    #expect(text.split(separator: "&").count == 8)
  }

  @Test func nonASCIIKeyIsEncodedAsUTF8() throws {
    let request = SaraminAPI.request(accessKey: "키값", now: at(1_796_052_600))
    #expect(try #require(query(request)).hasPrefix("access-key=%ED%82%A4%EA%B0%92&"))
  }

  @Test func countIsClampedToTheDocumentedRange() throws {
    func countPart(_ count: Int) throws -> Substring? {
      let text = try #require(query(SaraminAPI.request(accessKey: "test-key", now: at(1_796_052_600), count: count)))
      return text.split(separator: "&").first { $0.hasPrefix("count=") }
    }
    #expect(try countPart(50) == "count=50")
    #expect(try countPart(110) == "count=110")
    #expect(try countPart(111) == "count=110")
    #expect(try countPart(500) == "count=110")
    #expect(try countPart(1) == "count=1")
    #expect(try countPart(0) == "count=1")
    #expect(try countPart(-5) == "count=1")
  }

  @Test func publishedMinIsMidnightKSTFourteenDaysBackAroundDayBoundaries() throws {
    func publishedMin(_ now: TimeInterval) throws -> String? {
      let text = try #require(query(SaraminAPI.request(accessKey: "test-key", now: at(now))))
      return text.split(separator: "&").first { $0.hasPrefix("published_min=") }.map(String.init)
    }
    // KST 2026-11-30 23:59:59 → 11월 30일 → 11월 16일 0시
    #expect(try publishedMin(1_796_050_799) == "published_min=1794754800")
    // KST 2026-12-01 00:00:00 → 12월 1일 → 11월 17일 0시
    #expect(try publishedMin(1_796_050_800) == "published_min=1794841200")
    // KST 2026-12-01 23:59:59 → 같은 날
    #expect(try publishedMin(1_796_137_199) == "published_min=1794841200")
    // KST 2026-12-02 00:00:00 → 하루 뒤
    #expect(try publishedMin(1_796_137_200) == "published_min=1794927600")
    // UTC 날짜로는 12월 1일이지만 KST로는 12월 2일 10시
    #expect(try publishedMin(1_796_173_200) == "published_min=1794927600")
  }
}

// MARK: - 응답

@Suite struct SaraminParseTests {
  @Test func readsAFullPosting() throws {
    let postings = try SaraminAPI.parse(body([job()]))

    #expect(
      postings == [
        JobPosting(
          id: "90001", company: "예시기업", title: "예시 공고 제목", jobCode: "백엔드/서버개발",
          experience: "경력 3년↑", opensAt: at(1_796_137_200), closing: .date(at(1_797_000_000)),
          url: URL(string: "https://example.com/jobs/90001?utm_source=job-search-api")!)
      ])
  }

  @Test func jobCodeUsesTheFirstNameAndBadlabelsBecomeNil() throws {
    let cases: [(Any?, String?)] = [
      ("서버개발, 웹개발", "서버개발"), ("  웹개발  ", "웹개발"), (",웹개발", "웹개발"), ("", nil), ("   ", nil), (nil, nil),
    ]
    for (raw, expected) in cases {
      let postings = try SaraminAPI.parse(body([job(jobCode: raw)]))
      #expect(postings.first?.jobCode == expected, "\(String(describing: raw))")
    }
    let noExperience = try SaraminAPI.parse(body([job(experience: nil)]))
    #expect(noExperience.first?.experience == nil)
  }

  @Test func timestampsMayBeNumbersOrStrings() throws {
    let postings = try SaraminAPI.parse(
      body([
        job(id: "1", opening: "1796137200", expiration: "1797000000"),
        job(id: "2", opening: 1_796_137_200, expiration: 1_797_000_000),
        job(id: "3", opening: 1_796_137_200.0, expiration: " 1797000000 "),
      ]))
    #expect(postings.count == 3)
    for posting in postings {
      #expect(posting.opensAt == at(1_796_137_200))
      #expect(posting.closing == .date(at(1_797_000_000)))
    }
  }

  @Test func idMayBeANumberOrAString() throws {
    let postings = try SaraminAPI.parse(body([job(id: 50_012_345), job(id: "50012346"), job(id: " 50012347 ")]))
    #expect(postings.map(\.id) == ["50012345", "50012346", "50012347"])
  }

  @Test func countAndTotalMayBeAnyTypeAndAreNotNeeded() throws {
    #expect(try SaraminAPI.parse(body([job()], count: "1", total: "1")).count == 1)
    #expect(try SaraminAPI.parse(body([job()], count: 1, total: 9_999)).count == 1)
    // 이 값들이 없어도 읽는다.
    #expect(try SaraminAPI.parse(jsonData(["jobs": ["job": [job()]]])).count == 1)
  }

  @Test func closeTypesOneToFour() throws {
    let postings = try SaraminAPI.parse(
      body([
        job(id: "1", closeCode: "1", expiration: "1797000000"),
        // 마감일이 없는 유형의 마감일 자리에는 먼 미래 값이 들어 있다. 쓰지 않는다.
        job(id: "2", closeCode: "2", expiration: "1988118000"),
        job(id: "3", closeCode: 3, expiration: "1988118000"),
        job(id: "4", closeCode: "4", expiration: nil),
        job(id: "5", closeCode: "2", expiration: nil),
      ]))
    #expect(
      postings.map(\.closing) == [.date(at(1_797_000_000)), .onHire, .always, .anytime, .onHire])
  }

  @Test func closeTypeOneNeedsAUsableExpiration() throws {
    let postings = try SaraminAPI.parse(
      body([
        job(id: "1", closeCode: "1", expiration: nil),
        job(id: "2", closeCode: "1", expiration: "0"),
        job(id: "3", closeCode: "1", expiration: "내일"),
        job(id: "4", closeCode: "1", expiration: "1797000000"),
      ]))
    #expect(postings.map(\.id) == ["4"])
  }

  @Test func unknownOrMissingCloseTypeFallsBackToTheExpirationDate() throws {
    let postings = try SaraminAPI.parse(
      body([
        job(id: "1", closeCode: nil, expiration: "1797000000"),
        job(id: "2", closeCode: "9", expiration: "1797000000"),
        job(id: "3", closeCode: nil, expiration: nil),
        job(id: "4", closeCode: "9", expiration: nil),
      ]))
    #expect(postings.map(\.id) == ["1", "2"])
    #expect(postings.map(\.closing) == [.date(at(1_797_000_000)), .date(at(1_797_000_000))])
  }

  @Test func postingsLackingRequiredFieldsAreSkippedAndOrderIsKept() throws {
    let postings = try SaraminAPI.parse(
      body([
        job(id: "1"),
        job(id: nil),
        job(id: "3", url: nil),
        job(id: "4", url: "javascript:alert(1)"),
        job(id: "5", url: "/relative/path"),
        job(id: "6", company: nil),
        job(id: "7", company: "   "),
        job(id: "8", title: nil),
        job(id: "9", title: ""),
        job(id: "10", opening: nil),
        job(id: "11", opening: "0"),
        job(id: "12", opening: "시작"),
        job(id: "13"),
      ]))
    #expect(postings.map(\.id) == ["1", "13"])
  }

  @Test func nonObjectEntriesAreSkipped() throws {
    let data = jsonData(["jobs": ["job": [job(id: "1"), "문자열", 7, NSNull(), job(id: "2")] as [Any]]])
    #expect(try SaraminAPI.parse(data).map(\.id) == ["1", "2"])
  }

  @Test func aSingleJobObjectAndAnAbsentOrEmptyJobListAreAccepted() throws {
    // 공고가 한 건이면 배열 대신 객체로 올 수 있다고 보고 받는다.
    #expect(try SaraminAPI.parse(jsonData(["jobs": ["count": 1, "job": job()]])).map(\.id) == ["90001"])
    #expect(try SaraminAPI.parse(jsonData(["jobs": ["count": 0, "start": 0, "total": "0"]])).isEmpty)
    #expect(try SaraminAPI.parse(jsonData(["jobs": ["count": 0, "job": [Any]()]])).isEmpty)
  }

  @Test func errorCodesAtTheTopLevelAndUnderResult() {
    let expected: [(Int, SaraminError)] = [
      (1, .badKey), (2, .badKey), (4, .quotaExceeded), (3, .failed), (99, .failed), (0, .failed), (7, .failed),
    ]
    for (code, error) in expected {
      let variants: [(String, Any)] = [
        ("top number", ["code": code, "message": "예시 메시지"]),
        ("top string", ["code": String(code), "message": "예시 메시지"]),
        ("result number", ["result": ["code": code, "message": "예시 메시지"]]),
        ("result string", ["result": ["code": String(code), "message": "예시 메시지"]]),
      ]
      for (name, object) in variants {
        #expect(throws: error, "\(name) \(code)") { try SaraminAPI.parse(jsonData(object)) }
      }
    }
  }

  @Test func theErrorCodeWinsEvenWhenJobsAreAlsoPresent() {
    let object: [String: Any] = ["code": 4, "jobs": ["job": [job()]]]
    #expect(throws: SaraminError.quotaExceeded) { try SaraminAPI.parse(jsonData(object)) }
  }

  @Test func aCodeThatIsNotANumberIsAFailure() {
    for code in ["abc", "", [1], ["x": 1]] as [Any] {
      #expect(throws: SaraminError.failed, "\(code)") { try SaraminAPI.parse(jsonData(["code": code])) }
    }
    // null은 없는 것과 같다.
    #expect((try? SaraminAPI.parse(jsonData(["code": NSNull(), "jobs": ["job": [Any]()]]))) == [])
  }

  @Test func bodiesWithoutTheExpectedShapeAreAFailure() {
    let bodies = [
      "", "not json", "<html><body>점검 중</body></html>", "[]", "123", "null", "\"jobs\"", "{}",
      "{\"jobs\": \"x\"}", "{\"jobs\": []}", "{\"jobs\": null}", "{\"result\": {}}", "{\"jobs\": {\"job\"",
    ]
    for text in bodies {
      #expect(throws: SaraminError.failed, "\(text)") { try SaraminAPI.parse(Data(text.utf8)) }
    }
  }
}

// MARK: - 오류와 값 모양

@Suite struct SaraminErrorTests {
  @Test func errorsCarryNoValuesSoNothingCanLeakKeyOrURL() {
    let probe = "test-key-leak-probe"
    let request = SaraminAPI.request(accessKey: probe, now: nowAt10)
    #expect(request.url?.absoluteString.contains(probe) == true)  // 요청에는 있다(받는 쪽이 그 주소로 부른다)

    for code in [1, 2, 3, 4, 99] {
      let error = (try? SaraminAPI.parse(jsonData(["code": code]))) == nil
      #expect(error)
    }
    let errors: [SaraminError] = [.noKey, .badKey, .quotaExceeded, .failed]
    for error in errors {
      let texts = [
        String(describing: error), String(reflecting: error), "\(error)", error.localizedDescription,
        "\(error as Error)",
      ]
      for text in texts {
        #expect(!text.contains(probe))
        #expect(!text.lowercased().contains("access-key"))
        #expect(!text.contains("http"))
      }
      #expect(Mirror(reflecting: error).children.isEmpty)
    }
  }

  @Test func postingAndClosingRoundTripThroughJSON() throws {
    let closings: [JobClosing] = [.date(at(1_797_000_000)), .onHire, .always, .anytime]
    for closing in closings {
      let original = posting("1", opens: 1_796_137_200, closing: closing)
      let data = try JSONEncoder().encode(original)
      #expect(try JSONDecoder().decode(JobPosting.self, from: data) == original)
    }
    #expect(posting("7", opens: 1).id == "7")
  }
}

// MARK: - 날로 묶기

@Suite struct JobBoardTests {
  @Test func groupsByKSTDayWithFixedLabelsAndDropsOthers() {
    let a = posting("a", opens: kstMidnightToday + 9 * 3600)  // 오늘 09:00
    let b = posting("b", opens: kstMidnightToday)  // 오늘 00:00:00 정각
    let late = posting("late", opens: kstMidnightToday + 23 * 3600)  // 오늘 23:00(아직 오지 않았어도 오늘 시작)
    let c = posting("c", opens: kstMidnightToday - 1)  // 어제 23:59:59
    let d = posting("d", opens: kstMidnightToday - day)  // 어제 00:00:00
    let e = posting("e", opens: kstMidnightToday - day - 12 * 3600)  // 그제 12:00
    let f = posting("f", opens: kstMidnightToday - 2 * day)  // 그제 00:00:00
    let tooOld = posting("old", opens: kstMidnightToday - 2 * day - 1)  // 3일 전 23:59:59
    let tomorrow = posting("tomorrow", opens: kstMidnightToday + day)  // 내일 00:00:00

    let groups = JobBoard.recent([tomorrow, tooOld, f, e, d, c, late, b, a], now: nowAt10)

    #expect(groups.map(\.label) == ["오늘 시작", "어제", "그제"])
    #expect(groups[0].postings.map(\.id) == ["late", "a", "b"])
    #expect(groups[1].postings.map(\.id) == ["c", "d"])
    #expect(groups[2].postings.map(\.id) == ["e", "f"])
  }

  @Test func emptyGroupsAreLeftOut() {
    let onlyYesterday = JobBoard.recent([posting("y", opens: kstMidnightToday - 3600)], now: nowAt10)
    #expect(onlyYesterday.map(\.label) == ["어제"])
    let todayAndTwoDaysAgo = JobBoard.recent(
      [posting("t", opens: kstMidnightToday + 60), posting("g", opens: kstMidnightToday - 2 * day + 60)], now: nowAt10)
    #expect(todayAndTwoDaysAgo.map(\.label) == ["오늘 시작", "그제"])
    #expect(JobBoard.recent([], now: nowAt10).isEmpty)
    #expect(JobBoard.recent([posting("old", opens: kstMidnightToday - 10 * day)], now: nowAt10).isEmpty)
  }

  @Test func equalStartTimesKeepTheirInputOrder() {
    let same = kstMidnightToday + 3600
    let groups = JobBoard.recent(
      [posting("z", opens: same), posting("a", opens: same), posting("m", opens: same + 1), posting("b", opens: same)],
      now: nowAt10)
    #expect(groups.first?.postings.map(\.id) == ["m", "z", "a", "b"])
  }

  @Test func dayIsDecidedByKSTNotByUTCOrTheDeviceTimeZone() {
    // 1_796_137_200 = KST 12월 2일 0시 = UTC 12월 1일 15시. UTC 날짜로 세면 어제가 된다.
    let now = at(1_796_137_200 + 60)  // KST 12월 2일 00:01
    let groups = JobBoard.recent(
      [posting("midnight", opens: 1_796_137_200), posting("before", opens: 1_796_137_199)], now: now)
    #expect(groups.map(\.label) == ["오늘 시작", "어제"])
    #expect(groups[0].postings.map(\.id) == ["midnight"])
    #expect(groups[1].postings.map(\.id) == ["before"])

    // 이 앱이 KST 날짜를 바꾸는 순간(UTC 15:00)에 `now`가 넘어가면 묶음도 하루씩 밀린다.
    let lastSecond = JobBoard.recent([posting("p", opens: 1_796_137_200)], now: at(1_796_137_200 + day - 1))
    #expect(lastSecond.map(\.label) == ["오늘 시작"])
    let nextDay = JobBoard.recent([posting("p", opens: 1_796_137_200)], now: at(1_796_137_200 + day))
    #expect(nextDay.map(\.label) == ["어제"])
  }

  @Test func groupIsIdentifiedByItsLabel() {
    let groups = JobBoard.recent([posting("t", opens: kstMidnightToday + 60)], now: nowAt10)
    #expect(groups.first?.id == "오늘 시작")
  }
}

// MARK: - 마감 글자

@Suite struct JobTextTests {
  @Test func fixedTypesReadAsWords() {
    #expect(JobText.closing(.onHire, now: nowAt10) == "채용 시")
    #expect(JobText.closing(.always, now: nowAt10) == "상시")
    #expect(JobText.closing(.anytime, now: nowAt10) == "수시")
  }

  @Test func dateCountsKSTCalendarDays() {
    // now = 12월 2일 10:00 KST
    #expect(JobText.closing(.date(at(kstMidnightToday + 18 * 3600)), now: nowAt10) == "D-day")
    #expect(JobText.closing(.date(at(kstMidnightToday + day - 1)), now: nowAt10) == "D-day")
    // 마감 시각이 지금보다 앞서도 같은 날이면 D-day다.
    #expect(JobText.closing(.date(at(kstMidnightToday + 9 * 3600)), now: nowAt10) == "D-day")
    #expect(JobText.closing(.date(at(kstMidnightToday + day)), now: nowAt10) == "D-1")
    #expect(JobText.closing(.date(at(kstMidnightToday + 2 * day - 1)), now: nowAt10) == "D-1")
    #expect(JobText.closing(.date(at(kstMidnightToday + 12 * day + 12 * 3600)), now: nowAt10) == "D-12")
    #expect(JobText.closing(.date(at(kstMidnightToday + 365 * day)), now: nowAt10) == "D-365")
  }

  @Test func pastDatesReadAsClosed() {
    #expect(JobText.closing(.date(at(kstMidnightToday - 1)), now: nowAt10) == "마감")
    #expect(JobText.closing(.date(at(kstMidnightToday - 30 * day)), now: nowAt10) == "마감")
  }

  @Test func theKSTMidnightBoundaryDecidesTheDay() {
    // 12월 1일 23:59:59 KST에는 12월 2일 0시 마감이 D-1, 0시가 되면 D-day, 그다음 날은 마감.
    let deadline = Date(timeIntervalSince1970: 1_796_137_200)
    #expect(JobText.closing(.date(deadline), now: at(1_796_137_199)) == "D-1")
    #expect(JobText.closing(.date(deadline), now: at(1_796_137_200)) == "D-day")
    #expect(JobText.closing(.date(deadline), now: at(1_796_137_200 + day - 1)) == "D-day")
    #expect(JobText.closing(.date(deadline), now: at(1_796_137_200 + day)) == "마감")
  }
}
