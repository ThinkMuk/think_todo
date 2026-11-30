import Foundation
import UserNotifications

/// 알림 권한 상태. 임시 허용(provisional)도 알림은 오므로 허용으로 본다.
enum NotificationAuthorization: Equatable, Sendable {
  case notDetermined
  case denied
  case authorized
}

/// 시스템 알림 센터가 해 주는 일 중 이 앱이 쓰는 것. 진짜(`SystemNotificationCenter`)와 가짜(`InMemoryNotificationCenter`)가 같이 쓴다.
/// "자기 것만 지운다"는 규칙은 `NotificationScheduler`에 있어서 둘 다 같은 코드로 시험된다.
protocol NotificationCenterClient: Sendable {
  func authorization() async -> NotificationAuthorization
  /// 시스템 권한 창을 띄운다(아직 정하지 않은 상태에서만 창이 뜬다). 허용했으면 true.
  func requestAuthorization() async -> Bool
  /// 아직 울리지 않고 대기 중인 알림의 식별자.
  func pendingIdentifiers() async -> [String]
  func removePending(identifiers: [String]) async
  /// 같은 식별자가 이미 있으면 덮는다.
  func add(_ notification: PlannedNotification) async throws
}

/// 계획을 알림 센터에 건다. 앱이 건 것(식별자 접두사 `daily-summary-`)만 지우고 다시 걸므로 다른 알림은 건드리지 않는다.
struct NotificationScheduler: Sendable {
  private let center: any NotificationCenterClient

  init(center: any NotificationCenterClient) {
    self.center = center
  }

  /// 대기 중인 자기 알림을 모두 지우고 `plan`에서 울릴 시각이 `now` 뒤인 것만 건다(지금 이 순간과 같거나 지난 것은 건너뛴다).
  func reschedule(_ plan: [PlannedNotification], now: Date = .now, calendar: Calendar = .current) async {
    await removeAll()
    for notification in plan {
      guard let fire = notification.fireDate(calendar: calendar), fire > now else { continue }
      // 한 건이 실패해도 나머지는 건다. 다음 재계산에서 다시 시도한다.
      try? await center.add(notification)
    }
  }

  /// 대기 중인 자기 알림을 모두 지운다.
  func removeAll() async {
    let own = await center.pendingIdentifiers().filter { $0.hasPrefix(DailySummaryPlanner.identifierPrefix) }
    guard !own.isEmpty else { return }
    await center.removePending(identifiers: own)
  }
}

/// 진짜 알림 센터. `UNUserNotificationCenter.current()`는 메서드 안에서만 부른다: 만드는 것만으로는 시스템에 아무것도 하지 않는다.
struct SystemNotificationCenter: NotificationCenterClient {
  func authorization() async -> NotificationAuthorization {
    let settings = await UNUserNotificationCenter.current().notificationSettings()
    switch settings.authorizationStatus {
    case .notDetermined: return .notDetermined
    case .authorized, .provisional: return .authorized
    #if os(iOS)
      case .ephemeral: return .authorized  // 앱 클립이 받는 임시 허용
    #endif
    case .denied: return .denied
    @unknown default: return .denied
    }
  }

  func requestAuthorization() async -> Bool {
    (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
  }

  func pendingIdentifiers() async -> [String] {
    await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier)
  }

  func removePending(identifiers: [String]) async {
    UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
  }

  func add(_ notification: PlannedNotification) async throws {
    let content = UNMutableNotificationContent()
    content.body = notification.body
    content.sound = .default
    let trigger = UNCalendarNotificationTrigger(dateMatching: notification.triggerComponents, repeats: false)
    let request = UNNotificationRequest(identifier: notification.identifier, content: content, trigger: trigger)
    try await UNUserNotificationCenter.current().add(request)
  }
}

/// 테스트와 미리보기가 쓰는 가짜 알림 센터. 시스템에 아무것도 하지 않고 메모리에만 둔다.
actor InMemoryNotificationCenter: NotificationCenterClient {
  private var status: NotificationAuthorization
  private let grantsOnRequest: Bool
  private var added: [String: PlannedNotification] = [:]
  /// 앱이 건 것이 아닌 대기 알림(다른 알림이 지워지지 않는지 볼 때 심는다).
  private var seeded: Set<String> = []
  /// `requestAuthorization()`을 부른 횟수.
  private(set) var requestCount = 0

  /// `grantsOnRequest`: 아직 정하지 않은 상태에서 권한 창이 뜨면 사용자가 허용하는지.
  init(authorization: NotificationAuthorization = .notDetermined, grantsOnRequest: Bool = true) {
    status = authorization
    self.grantsOnRequest = grantsOnRequest
  }

  /// 걸려 있는 앱의 알림.
  var notifications: [PlannedNotification] { Array(added.values) }

  func setAuthorization(_ authorization: NotificationAuthorization) {
    status = authorization
  }

  func seedPending(identifier: String) {
    seeded.insert(identifier)
  }

  func authorization() -> NotificationAuthorization { status }

  func requestAuthorization() -> Bool {
    requestCount += 1
    if status == .notDetermined { status = grantsOnRequest ? .authorized : .denied }
    return status == .authorized
  }

  func pendingIdentifiers() -> [String] {
    (Array(added.keys) + seeded).sorted()
  }

  func removePending(identifiers: [String]) {
    for identifier in identifiers {
      added[identifier] = nil
      seeded.remove(identifier)
    }
  }

  func add(_ notification: PlannedNotification) {
    added[notification.identifier] = notification
  }
}
