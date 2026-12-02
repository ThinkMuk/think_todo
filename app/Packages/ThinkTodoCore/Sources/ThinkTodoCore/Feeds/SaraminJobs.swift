import Foundation

/// 공고가 닫히는 방식. 접수 마감일이 있는 공고만 날짜를 갖는다(사람인 `close-type.code` 1).
public enum JobClosing: Codable, Equatable, Sendable {
  case date(Date)  // 1 접수 마감일
  case onHire  // 2 채용 시
  case always  // 3 상시
  case anytime  // 4 수시
}

/// 사람인 Open API가 돌려준 채용 공고 한 건(앱이 쓰는 값만 남긴 것).
public struct JobPosting: Codable, Equatable, Sendable, Identifiable {
  public var id: String
  public var company: String
  public var title: String
  /// `position.job-code.name`(쉼표로 이은 직무 이름) 중 첫 번째. 없으면 nil.
  public var jobCode: String?
  public var experience: String?
  /// 공고가 열린 때(`opening-timestamp`).
  public var opensAt: Date
  public var closing: JobClosing
  public var url: URL

  public init(
    id: String, company: String, title: String, jobCode: String? = nil, experience: String? = nil,
    opensAt: Date, closing: JobClosing, url: URL
  ) {
    self.id = id
    self.company = company
    self.title = title
    self.jobCode = jobCode
    self.experience = experience
    self.opensAt = opensAt
    self.closing = closing
    self.url = url
  }
}

/// 사람인 호출 실패 종류. 값을 싣지 않아서 오류를 찍거나 기록해도 키·주소가 새지 않는다.
public enum SaraminError: Error, Equatable, Sendable {
  case noKey  // 저장된 키가 없다
  case badKey  // 키가 틀렸거나 쓸 수 없다(응답 code 1·2)
  case quotaExceeded  // 하루 호출 한도를 넘었다(응답 code 4)
  case failed  // 그 밖의 실패·모르는 응답 모양
}

/// 사람인 채용공고 검색 API(`GET /job-search`)의 요청과 응답 해석. 네트워크는 하지 않는다.
public enum SaraminAPI {
  public static let endpoint = URL(string: "https://oapi.saramin.co.kr/job-search")!

  /// 14일 전 0시(KST)부터 올라온 IT 개발·데이터 공고(직무 중분류 2) 중 상장사(`kospi+kosdaq`) 직접입사 공고를 최신순으로.
  /// 질의 문자열은 `+`를 그대로 두어야 해서 직접 이어 붙인다(`URLQueryItem`은 `+`를 `%2B`로 바꾼다).
  /// 접근 키만 퍼센트 인코딩한다. `count`는 문서 범위 1...110으로 맞춘다.
  public static func request(accessKey: String, now: Date, count: Int = 100) -> URLRequest {
    let publishedMin = (KST.dayNumber(of: now) - 14) * 86_400 - KST.offset
    let query = [
      "access-key=\(percentEncoded(accessKey))",
      "job_mid_cd=2",
      "sr=directhire",
      "published_min=\(publishedMin)",
      "sort=pd",
      "count=\(min(max(count, 1), 110))",
      "start=0",
      "stock=kospi+kosdaq",
    ].joined(separator: "&")

    var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
    components?.percentEncodedQuery = query

    var request = URLRequest(url: components?.url ?? endpoint)
    request.httpMethod = "GET"
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.cachePolicy = .reloadIgnoringLocalCacheData
    return request
  }

  /// 응답 본문에서 공고를 읽는다. 본문의 `code`(최상위 또는 `result` 아래)가 있으면 공고보다 먼저 오류로 본다.
  /// 필수 값(id·열린 주소·회사·제목·시작 시각·마감 정보)이 모자란 공고는 건너뛰고 나머지 순서는 그대로 둔다.
  /// 숫자·시각은 숫자로도 글자로도 받는다. 공고가 한 건이면 배열 대신 객체로 올 수 있어 그것도 받는다.
  public static func parse(_ data: Data) throws(SaraminError) -> [JobPosting] {
    let parsed: Any
    do {
      parsed = try JSONSerialization.jsonObject(with: data)
    } catch {
      throw .failed
    }
    guard let root = parsed as? [String: Any] else { throw .failed }

    let containers: [[String: Any]?] = [root, FeedJSON.object(root["result"])]
    for container in containers {
      guard let container, let raw = container["code"], !(raw is NSNull) else { continue }
      guard let code = FeedJSON.int(raw) else { throw .failed }
      switch code {
      case 1, 2: throw .badKey
      case 4: throw .quotaExceeded
      default: throw .failed
      }
    }

    guard let jobs = FeedJSON.object(root["jobs"]) else { throw .failed }
    let entries: [Any]
    switch jobs["job"] {
    case let list as [Any]: entries = list
    case let single as [String: Any]: entries = [single]
    default: entries = []
    }
    return entries.compactMap { FeedJSON.object($0).flatMap(posting(from:)) }
  }

  private static func posting(from object: [String: Any]) -> JobPosting? {
    let position = FeedJSON.object(object["position"])
    guard let id = FeedJSON.string(object["id"]) ?? FeedJSON.int(object["id"]).map(String.init),
      let url = FeedLink.openable(FeedJSON.string(object["url"]).flatMap { URL(string: $0) }),
      let company = FeedJSON.string(
        FeedJSON.object(FeedJSON.object(object["company"])?["detail"])?["name"]),
      let title = FeedJSON.string(position?["title"]),
      let opensAt = FeedJSON.date(unixSeconds: object["opening-timestamp"]),
      let closing = closing(of: object)
    else { return nil }

    return JobPosting(
      id: id, company: company, title: title,
      jobCode: firstName(FeedJSON.string(FeedJSON.object(position?["job-code"])?["name"])),
      experience: FeedJSON.string(FeedJSON.object(position?["experience-level"])?["name"]),
      opensAt: opensAt, closing: closing, url: url)
  }

  /// `close-type.code`로 가른다(객체의 `code`도, 값 하나로 와도 받는다). 1과 모르는·없는 코드는 마감일이 있어야 하고,
  /// 2·3·4는 마감일 자리에 먼 미래 값이 들어 있어도 쓰지 않는다.
  private static func closing(of object: [String: Any]) -> JobClosing? {
    let closeType = object["close-type"]
    let code = FeedJSON.int(FeedJSON.object(closeType)?["code"] ?? closeType)
    switch code {
    case 2: return .onHire
    case 3: return .always
    case 4: return .anytime
    default:
      return FeedJSON.date(unixSeconds: object["expiration-timestamp"]).map(JobClosing.date)
    }
  }

  /// 쉼표로 이은 이름 중 비지 않은 첫 번째.
  private static func firstName(_ names: String?) -> String? {
    names?.split(separator: ",")
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .first { !$0.isEmpty }
  }

  /// 영문·숫자와 `-._~` 말고는 UTF-8 바이트마다 `%XX`(대문자)로 바꾼다.
  private static func percentEncoded(_ text: String) -> String {
    var result = ""
    for byte in text.utf8 {
      switch byte {
      case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
        UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "-"), UInt8(ascii: "."),
        UInt8(ascii: "_"), UInt8(ascii: "~"):
        result.append(Character(UnicodeScalar(byte)))
      default:
        result += (byte < 16 ? "%0" : "%") + String(byte, radix: 16, uppercase: true)
      }
    }
    return result
  }
}

/// 날로 묶은 공고. `label`이 곧 식별자다.
public struct JobGroup: Equatable, Sendable, Identifiable {
  public var label: String
  public var postings: [JobPosting]
  public var id: String { label }

  public init(label: String, postings: [JobPosting]) {
    self.label = label
    self.postings = postings
  }
}

/// 공고를 올라온 날(KST)로 묶는 순수 함수.
public enum JobBoard {
  private static let labels = ["오늘 시작", "어제", "그제"]

  /// 시작일(KST)이 오늘·어제·그제인 공고를 이 순서로 묶는다. 더 오래됐거나 내일 이후인 공고와 빈 묶음은 뺀다.
  /// 묶음 안은 시작 시각이 늦은 것부터, 같으면 들어온 순서대로 둔다.
  public static func recent(_ postings: [JobPosting], now: Date) -> [JobGroup] {
    let today = KST.dayNumber(of: now)
    var buckets = [[JobPosting]](repeating: [], count: labels.count)
    for posting in postings {
      let age = today - KST.dayNumber(of: posting.opensAt)
      if buckets.indices.contains(age) { buckets[age].append(posting) }
    }
    return buckets.enumerated().compactMap { age, bucket in
      guard !bucket.isEmpty else { return nil }
      let sorted = bucket.enumerated().sorted { left, right in
        left.element.opensAt != right.element.opensAt
          ? left.element.opensAt > right.element.opensAt : left.offset < right.offset
      }
      return JobGroup(label: labels[age], postings: sorted.map(\.element))
    }
  }
}

/// 공고 줄에 붙는 마감 글자.
public enum JobText {
  /// 마감일은 KST 날짜로 센다: 같은 날 `D-day`, 지났으면 `마감`, 앞이면 `D-N`.
  public static func closing(_ closing: JobClosing, now: Date) -> String {
    switch closing {
    case .date(let date):
      let days = KST.dayNumber(of: date) - KST.dayNumber(of: now)
      if days < 0 { return "마감" }
      return days == 0 ? "D-day" : "D-\(days)"
    case .onHire: return "채용 시"
    case .always: return "상시"
    case .anytime: return "수시"
    }
  }
}

/// 한국 표준시(UTC+9) 날짜 계산. 기기 시간대를 보지 않는다.
enum KST {
  static let offset = 9 * 3600

  /// 1970-01-01(KST)부터 센 날 번호. 시각 값이 이상해도(무한·아주 큼) 죽지 않게 범위를 자른다.
  static func dayNumber(of date: Date) -> Int {
    let seconds = date.timeIntervalSince1970
    guard seconds.isFinite else { return 0 }
    let clamped = min(max(seconds, -9e15), 9e15).rounded(.down)
    return CivilCalendar.floorDiv(Int(clamped) + offset, 86_400)
  }
}
