import Foundation
import Observation
import ThinkTodoCore

/// 사람인 채용 공고. 키는 키 보관소에서 부를 때마다 읽어 요청을 만드는 동안만 쥐고, 필드·캐시·로그·오류에 두지 않는다.
/// 받기 오류는 이유를 버리고 실패로만 센다(오류 값에 키가 든 주소가 실릴 수 있다).
/// 키가 없거나 틀리면 캐시된 목록은 숨긴다. 한도(code 4)면 목록을 그대로 두고, 그 KST 날짜에는 자동으로 다시 부르지 않는다.
@MainActor @Observable
final class JobsModel {
  /// 카드가 보이는 모습. 키·한도 문제가 있으면 그것이 먼저다.
  enum Status: Equatable {
    case noKey
    case badKey
    case quotaExceeded
    case loading
    case loaded
    case staleFailed
    case failed
    case empty
  }

  /// 마지막으로 받은 뒤 이만큼(6시간) 넘으면 `refreshIfStale`이 다시 받는다.
  static let staleInterval: TimeInterval = 6 * 3600
  /// 한 번에 받는 공고 수(사람인 문서 한도 안).
  static let requestCount = 100

  private(set) var state = FeedState<[JobPosting]>()

  /// 가장 최근 받기가 알려 준 키·한도 문제. 성공하거나 다른 결과가 오면 바뀐다.
  private enum Notice: Equatable {
    case noKey
    case badKey
    case quotaExceeded
  }
  private var notice: Notice?
  /// 묶음(오늘·어제·그제)을 셈하는 기준 시각. 날이 바뀐 것을 요청 없이 반영하려고 부를 때마다 옮긴다.
  private var asOf: Date
  /// 한도에 걸린 KST 날짜. 이 날에는 자동으로 부르지 않는다. 성공하면 지운다(앱을 끄면 사라진다).
  @ObservationIgnored private var quotaDay: CalendarDate?
  /// 키가 바뀔 때마다 올린다. 받는 동안 키가 바뀌었으면 그 받기의 결과는 옛 키의 것이라 버린다.
  @ObservationIgnored private var generation = 0

  private let fetcher: any FeedFetching
  private let keyStore: any APIKeyStore
  private let cache: FeedCache

  init(fetcher: any FeedFetching, keyStore: any APIKeyStore, cache: FeedCache, now: Date) {
    self.fetcher = fetcher
    self.keyStore = keyStore
    self.cache = cache
    asOf = now
    if let cached: (value: [JobPosting], savedAt: Date) = cache.load(FeedCache.Name.saramin) {
      state.value = cached.value
      state.fetchedAt = cached.savedAt
    }
  }

  /// 시작일 기준으로 묶은 목록. 키가 없거나 틀리면 숨긴다.
  var groups: [JobGroup] {
    guard notice != .noKey, notice != .badKey, let postings = state.value else { return [] }
    return JobBoard.recent(postings, now: asOf)
  }

  var status: Status {
    switch notice {
    case .noKey: return .noKey
    case .badKey: return .badKey
    case .quotaExceeded: return .quotaExceeded
    case nil: break
    }
    // 받은 공고가 있어도 보일 묶음이 없으면(모두 오래됨) 빈 목록으로 본다.
    let shown = FeedState(
      value: state.value == nil ? nil : groups, fetchedAt: state.fetchedAt, isLoading: state.isLoading,
      refreshFailed: state.refreshFailed)
    switch shown.status {
    case .loading: return .loading
    case .loaded: return .loaded
    case .staleFailed: return .staleFailed
    case .failed: return .failed
    case .empty: return .empty
    }
  }

  /// 지금 새로 받는다. 이미 받는 중이면 아무것도 하지 않는다. 키가 없으면 요청 없이 `noKey`가 된다.
  func refresh(now: Date) async {
    guard !state.isLoading else { return }
    state.isLoading = true
    asOf = now
    let gen = generation

    let stored = await keyStore.load()
    // 키를 읽는 사이에 키가 바뀌었으면 `keyChanged`가 새로 받는다. 이 받기는 상태를 건드리지 않는다(`isLoading`도 그쪽 것이다).
    guard gen == generation else { return }
    guard let key = AppEnvironment.normalizedKey(stored) else {
      state.isLoading = false
      notice = .noKey
      return
    }
    // 받기와 해석을 따로 둔다: 받기 오류는 주소를 실을 수 있어 통째로 버린다.
    let request = SaraminAPI.request(accessKey: key, now: now, count: Self.requestCount)
    let data: Data?
    do {
      data = try await fetcher.data(for: request)
    } catch {
      data = nil
    }
    // 받는 사이에 키가 바뀌었으면 옛 키의 답이다: 목록·알림·캐시·`isLoading` 어느 것도 건드리지 않는다.
    guard gen == generation else { return }
    state.isLoading = false
    // 취소된 받기는 실패로 치지 않는다(화면이 사라지며 끊긴 것).
    guard !Task.isCancelled else { return }

    guard let data else {
      fail()
      return
    }
    do {
      let postings = try SaraminAPI.parse(data)
      state.value = postings
      state.fetchedAt = now
      state.refreshFailed = false
      notice = nil
      quotaDay = nil
      cache.save(postings, as: FeedCache.Name.saramin, at: now)
    } catch {
      switch error {
      case .noKey: notice = .noKey
      case .badKey: notice = .badKey
      case .quotaExceeded:
        notice = .quotaExceeded
        quotaDay = Self.kstDay(now)
      case .failed: fail()
      }
    }
  }

  /// 키를 저장하거나 지웠다. 받는 중이던 것은 옛 키의 요청이라 버리고(그 답은 상태에 닿지 않는다) 새로 받는다.
  func keyChanged(now: Date) async {
    generation += 1
    state.isLoading = false
    // "키가 틀림"은 옛 키에 대한 말이다. 새 키는 아직 확인하지 않았으니 그 표시를 물려주지 않는다.
    if notice == .badKey { notice = nil }
    await refresh(now: now)
  }

  /// 6시간을 넘었거나 받은 적이 없을 때만 받는다.
  /// 키가 없으면 캐시가 신선해도 요청 없이 "키 없음"이다(저장해 둔 목록을 키 없이 보이지 않는다).
  /// 한도에 걸린 KST 날짜에는 부르지 않고, 날짜가 바뀌었으면 6시간이 안 지났어도 다시 부른다.
  /// 받지 않는 경우에도 묶음은 지금 날짜로 다시 센다(자정을 넘기면 "오늘 시작"이 "어제"가 된다).
  func refreshIfStale(now: Date) async {
    guard !state.isLoading else { return }
    asOf = now
    let gen = generation
    let stored = await keyStore.load()
    // 키를 읽는 사이에 키가 바뀌었으면 `keyChanged`가 맡는다.
    guard gen == generation else { return }
    guard AppEnvironment.normalizedKey(stored) != nil else {
      notice = .noKey
      return
    }
    // 키가 없다고 해 두었는데 이제 있다(키 읽기가 한 번 비었거나 밖에서 생겼다): 캐시가 신선해도 받아서 푼다.
    if notice == .noKey {
      await refresh(now: now)
      return
    }
    if let quotaDay {
      guard quotaDay != Self.kstDay(now) else { return }
      await refresh(now: now)
      return
    }
    guard state.isStale(now: now, after: Self.staleInterval) else { return }
    await refresh(now: now)
  }

  /// 키를 받았는데 받기나 해석이 실패했다. 지난 목록과 받은 시각은 그대로 둔다.
  /// 키가 틀렸다는 표시(`badKey`)는 네트워크 오류로 지우지 않는다: 키가 맞다고 확인된 것이 아니라서 캐시 목록을 다시 보이면 안 된다.
  private func fail() {
    state.refreshFailed = true
    if notice != .badKey { notice = nil }
  }

  /// 코어의 `KST`는 모듈 밖에서 못 쓴다. 같은 UTC+9로 날짜를 센다.
  private static func kstDay(_ date: Date) -> CalendarDate {
    CalendarDate.today(in: TimeZone(secondsFromGMT: 9 * 3600) ?? .gmt, now: date)
  }
}

/// 키가 출력에 섞이지 않게 한다(`AppEnvironment`와 같은 이유). 필드에 키는 없지만 목록과 보관소가 찍히지 않게 비운다.
extension JobsModel: CustomReflectable {
  nonisolated var customMirror: Mirror { Mirror(self, children: []) }
}
