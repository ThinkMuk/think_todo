import Foundation
import ThinkTodoCore
import os

/// 위젯이 타임라인을 만들 때 서버와 동기화해도 되는지 가르는 규칙과, 그 기록(앱 그룹 `UserDefaults`).
///
/// 위젯은 한 번에 여러 개가 같은 프로세스에서 `timeline()`을 부르고, 체크·날짜 고르기 인텐트도 다시 읽게 하므로,
/// 마지막 시도 뒤 `minimumInterval`이 지나지 않았으면 동기화하지 않고 로컬만 읽는다. 아이폰 앱도 앞에서 동기화를 시작할 때(`recordStart`)와
/// 서버와 맞췄을 때(`recordSuccess`) 같은 시각을 남긴다. 그러면 앱이 앞에 있는 동안 위젯은 서버를 부르지 않는다.
///
/// 체크·날짜 고르기 인텐트는 조작한 시각을 남기고(`recordInteraction`), 그 직후(`interactionWindow` 안)의 타임라인은 동기화를 건너뛴다.
/// 동기화를 기다리느라 눌린 결과가 최대 10초 늦게 보이는 것을 막는다. 건너뛴 동기화는 곧 다시 만드는 타임라인(`interactionRetryInterval`)이 한다.
///
/// 이 파일은 앱과 위젯이 함께 컴파일한다. 앱 전용 타입(`AppEnvironment`)을 부르지 않는다.
enum SyncGate {
  /// 위젯이 서버를 부르는 최소 간격(마지막 시도 시각부터).
  static let minimumInterval: TimeInterval = 15 * 60

  /// 체크·날짜 고르기 직후로 보는 시간. 이 안의 타임라인은 동기화하지 않는다(경계 포함).
  static let interactionWindow: TimeInterval = 5

  /// 방금 조작 때문에 동기화를 건너뛴 타임라인이 다시 만들어지는 간격(타임라인을 만든 지금부터 센다). 미뤄진 동기화가 곧 돌게 짧다.
  static let interactionRetryInterval: TimeInterval = 90

  /// 서버 주소를 앱이 저장하는 키. `AppEnvironment.serverURLKey`와 같은 값이어야 한다(테스트가 맞는지 본다).
  /// 위젯은 `AppEnvironment`를 컴파일하지 않아서 값을 따로 둔다.
  static let serverURLKey = "serverURL"
  static let lastAttemptKey = "widgetSync.lastAttempt"
  static let lastResultKey = "widgetSync.lastResult"
  static let lastInteractionKey = "widgetSync.lastInteraction"

  /// 동기화를 시도한 결과. 값은 글자로 저장된다(앱을 새로 올려도 읽힌다).
  /// `skippedRecentInteraction`은 돌려주기만 하고 기록하지 않는다(시도가 아니라서 마지막 결과를 덮지 않는다).
  enum Result: String, Equatable, Sendable {
    case synced, offline, unauthorized, pushRejected, noKey, noServer, timeout
    /// 체크·날짜 고르기 직후라 동기화를 건너뛰었다. 시도 시각도 남기지 않는다.
    case skippedRecentInteraction
  }

  /// 시도 시각을 남기고 동기화해도 되는지에 대한 판단.
  enum Claim: Equatable, Sendable {
    /// 해도 된다(시도 시각을 남긴다).
    case proceed
    /// 마지막 시도가 `minimumInterval` 안이다.
    case tooSoon
    /// 방금 조작이 있었다(`interactionWindow` 안).
    case recentInteraction
  }

  /// 엔진의 결과를 기록 값으로 바꾼다.
  static func result(for outcome: SyncEngine.Outcome) -> Result {
    switch outcome {
    case .synced: .synced
    case .offline: .offline
    case .unauthorized: .unauthorized
    case .pushRejected: .pushRejected
    }
  }

  /// 지금 동기화해도 되는가: 마지막 시도가 없거나, 지난 시간이 `minimumInterval` 이상이거나, 마지막 시도가 미래(시계를 되돌림)일 때.
  static func shouldSync(now: Date, last: Date?, minimumInterval: TimeInterval = SyncGate.minimumInterval) -> Bool {
    guard let last else { return true }
    let elapsed = now.timeIntervalSince(last)
    return elapsed < 0 || elapsed >= minimumInterval
  }

  /// 방금 조작했는가: 조작 시각이 `now`보다 앞이거나 같고 `window` 안(경계 포함)일 때. 없거나 미래 시각(시계를 되돌림)이면 아니다.
  static func isRecentInteraction(now: Date, last: Date?, window: TimeInterval = SyncGate.interactionWindow) -> Bool {
    guard let last else { return false }
    let elapsed = now.timeIntervalSince(last)
    return elapsed >= 0 && elapsed <= window
  }

  /// 동기화 판단. 방금 조작이 가드보다 먼저다: 가드가 닫힌 까닭이 다른 타임라인의 진행 중인 동기화일 수 있어서(그 결과를 곧 다시 읽어야 한다),
  /// 조작 직후의 타임라인은 가드와 상관없이 `recentInteraction`으로 돌려 짧게 다시 만들게 한다(`refreshInterval`).
  static func decide(
    now: Date, lastAttempt: Date?, lastInteraction: Date?, minimumInterval: TimeInterval = SyncGate.minimumInterval,
    interactionWindow: TimeInterval = SyncGate.interactionWindow
  ) -> Claim {
    if isRecentInteraction(now: now, last: lastInteraction, window: interactionWindow) { return .recentInteraction }
    return shouldSync(now: now, last: lastAttempt, minimumInterval: minimumInterval) ? .proceed : .tooSoon
  }

  /// 다음 타임라인을 새로 받을 때까지의 간격(타임라인을 만든 지금부터 센다). 보통은 `minimumInterval`이고,
  /// 방금 조작 때문에 동기화를 건너뛰었으면 미뤄진 동기화가 곧 돌게 `interactionRetryInterval`이다.
  static func refreshInterval(after result: Result?) -> TimeInterval {
    result == .skippedRecentInteraction ? interactionRetryInterval : minimumInterval
  }

  // MARK: - 기록

  /// 확인과 기록을 한 프로세스 안에서 나눠 할 수 없게 하는 자물쇠. 위젯 여러 개가 동시에 `timeline()`을 불러도 하나만 통과한다.
  /// `UserDefaults`는 `Sendable`이 아니어서 `Sendable`을 요구하지 않는 `withLockUnchecked`로 잠근다(스레드 안전한 타입이다).
  private static let claimLock = OSAllocatedUnfairLock()

  /// 마지막 시도 시각. 없으면 nil.
  static func lastAttempt(in defaults: UserDefaults) -> Date? {
    defaults.object(forKey: lastAttemptKey) as? Date
  }

  static func lastResult(in defaults: UserDefaults) -> Result? {
    defaults.string(forKey: lastResultKey).flatMap(Result.init(rawValue:))
  }

  /// 마지막으로 체크·날짜 고르기를 조작한 시각. 없으면 nil.
  static func lastInteraction(in defaults: UserDefaults) -> Date? {
    defaults.object(forKey: lastInteractionKey) as? Date
  }

  /// 동기화 판단(`decide`)을 내리고, 해도 되면(`proceed`) 시도 시각을 `now`로 남긴다. 아니면 아무것도 쓰지 않는다.
  /// 네트워크를 부르기 전에 쓴다(뒤에 오는 다른 위젯이 같은 시각을 보고 건너뛰게). 확인과 기록이 한 자물쇠 안에서 끝난다.
  static func claim(
    now: Date, in defaults: UserDefaults, minimumInterval: TimeInterval = SyncGate.minimumInterval,
    interactionWindow: TimeInterval = SyncGate.interactionWindow
  ) -> Claim {
    claimLock.withLockUnchecked {
      let decision = decide(
        now: now, lastAttempt: lastAttempt(in: defaults), lastInteraction: lastInteraction(in: defaults),
        minimumInterval: minimumInterval, interactionWindow: interactionWindow)
      if decision == .proceed { defaults.set(now, forKey: lastAttemptKey) }
      return decision
    }
  }

  static func record(_ result: Result, in defaults: UserDefaults) {
    defaults.set(result.rawValue, forKey: lastResultKey)
  }

  /// 체크·날짜 고르기를 조작한 시각을 남긴다. 인텐트가 위젯을 다시 그리게 하기 직전에 부른다.
  static func recordInteraction(at date: Date, in defaults: UserDefaults) {
    defaults.set(date, forKey: lastInteractionKey)
  }

  /// 앱이 동기화를 시작할 때 시도 시각만 남긴다(결과는 남기지 않는다). 끝이 오프라인이나 거절이어도 시도다.
  /// 앱이 앞에서 서버를 부르는 동안 위젯이 겹쳐 서버를 부르지 않게 한다.
  static func recordStart(at date: Date, in defaults: UserDefaults) {
    claimLock.withLockUnchecked { defaults.set(date, forKey: lastAttemptKey) }
  }

  /// 앱이 동기화를 마쳤을 때(서버와 맞춘 `.synced`, `.pushRejected`) 시각과 결과를 함께 남긴다.
  static func recordSuccess(_ outcome: SyncEngine.Outcome, at date: Date, in defaults: UserDefaults) {
    claimLock.withLockUnchecked {
      defaults.set(date, forKey: lastAttemptKey)
      record(result(for: outcome), in: defaults)
    }
  }

  // MARK: - 서버 주소

  /// 앱이 저장한 서버 주소. 없거나 쓸 수 없는 값(http·https가 아니거나 호스트가 없음)이면 nil.
  static func serverURL(in defaults: UserDefaults) -> URL? {
    guard let saved = defaults.string(forKey: serverURLKey), let url = URL(string: saved),
      let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
      let host = url.host(percentEncoded: false), !host.isEmpty
    else { return nil }
    return url
  }
}
