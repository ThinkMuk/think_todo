import Foundation

/// 카드가 보이는 다섯 가지 모습.
enum FeedStatus: Equatable {
  case loading  // 보여 줄 것이 아직 없고 받는 중이다
  case loaded  // 목록이 있다(받는 중이어도 지난 목록을 그대로 보인다)
  case staleFailed  // 목록은 있는데 방금 새로 받기가 실패했다
  case failed  // 보여 줄 것이 없고 받기도 실패했다
  case empty  // 받았는데 비어 있다
}

/// 한 출처의 값과 받기 상태. 값은 캐시에서 읽은 것일 수도 있다.
struct FeedState<Value> {
  var value: Value?
  /// `value`를 받은(캐시면 저장한) 시각.
  var fetchedAt: Date?
  var isLoading = false
  /// 마지막 새로 받기가 실패했다. 성공하면 내려간다.
  var refreshFailed = false

  /// 마지막으로 받은 뒤 `interval`초를 넘겼다. 받은 적이 없으면 넘긴 것으로 본다.
  func isStale(now: Date, after interval: TimeInterval) -> Bool {
    guard let fetchedAt else { return true }
    return now.timeIntervalSince(fetchedAt) > interval
  }
}

extension FeedState: Equatable where Value: Equatable {}

extension FeedState where Value: Collection {
  var status: FeedStatus {
    guard let value else { return refreshFailed && !isLoading ? .failed : .loading }
    if value.isEmpty { return refreshFailed ? .failed : .empty }
    return refreshFailed ? .staleFailed : .loaded
  }
}
