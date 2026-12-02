import Foundation
import ThinkTodoCore

/// 설정 화면의 "연결 확인" 결과. 값을 싣지 않아서 찍어도 키가 새지 않는다.
enum SaraminCheckResult: Equatable, Sendable {
  case connected
  case badKey
  case quotaExceeded
  case failed
}

/// 키를 저장하기 전에 한 번 불러 보는 호출. 공고는 한 건만 받고 저장하지 않는다.
enum SaraminCheck {
  /// 키는 앞뒤 공백을 떼고 쓴다. 빈 키는 요청 없이 `badKey`다. 받기 오류는 이유를 버리고 `failed`로만 알린다.
  static func run(key: String, fetcher: any FeedFetching, now: Date) async -> SaraminCheckResult {
    guard let key = AppEnvironment.normalizedKey(key) else { return .badKey }
    let data: Data
    do {
      data = try await fetcher.data(for: SaraminAPI.request(accessKey: key, now: now, count: 1))
    } catch {
      return .failed
    }
    do {
      _ = try SaraminAPI.parse(data)
      return .connected
    } catch {
      switch error {
      case .badKey, .noKey: return .badKey
      case .quotaExceeded: return .quotaExceeded
      case .failed: return .failed
      }
    }
  }
}
