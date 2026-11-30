import Foundation
import Observation
import SwiftUI
import ThinkTodoCore

/// 아침 알림의 설정(켜짐, 시각)과 알림 계획을 다시 계산하는 일.
///
/// 설정은 `UserDefaults`에 둔다. 기본은 꺼짐, 오전 8시. 권한은 사용자가 설정에서 켤 때만 묻고 앱을 켤 때는 묻지 않는다.
/// 권한이 없으면 알림을 걸지 않고 켜짐 상태는 그대로 둔다(설정 화면이 안내 한 줄을 보인다). 권한은 `refresh()`마다
/// 다시 읽으므로, 사용자가 시스템 설정에서 허용하고 돌아와 앞으로 나오면 곧바로 걸린다.
///
/// `refresh()`는 연달아 불려도 겹쳐 돌지 않는다: 도는 중에 온 요청은 한 번 더 돌라는 표시만 남기고, 끝난 뒤 최신 설정과
/// 저장소로 한 번 더 계산한다.
@MainActor @Observable
final class MorningNotificationModel {
  static let enabledKey = "morningNotification.enabled"
  static let hourKey = "morningNotification.hour"
  static let minuteKey = "morningNotification.minute"
  static let defaultHour = 8
  static let defaultMinute = 0
  /// 오늘부터 며칠 앞까지 걸어 둘지.
  static let windowDays = 7

  private(set) var isEnabled: Bool
  private(set) var hour: Int
  private(set) var minute: Int
  /// 마지막으로 읽은 알림 권한. 아직 읽지 않았으면 nil.
  private(set) var permission: NotificationAuthorization?

  /// 켜 뒀는데 권한이 없어 알림이 걸리지 않는다. 설정 화면이 안내 한 줄을 보인다.
  var permissionMissing: Bool {
    guard isEnabled, let permission else { return false }
    return permission != .authorized
  }

  @ObservationIgnored private let store: any LocalStore
  @ObservationIgnored private let center: any NotificationCenterClient
  @ObservationIgnored private let defaults: UserDefaults
  @ObservationIgnored private let now: @Sendable () -> Date
  @ObservationIgnored private var isRefreshing = false
  @ObservationIgnored private var needsAnotherRefresh = false

  init(
    store: any LocalStore, center: any NotificationCenterClient, defaults: UserDefaults,
    now: @escaping @Sendable () -> Date = { Date() }
  ) {
    self.store = store
    self.center = center
    self.defaults = defaults
    self.now = now
    isEnabled = defaults.bool(forKey: Self.enabledKey)
    hour = Self.clamped(defaults.object(forKey: Self.hourKey) as? Int ?? Self.defaultHour, 0...23)
    minute = Self.clamped(defaults.object(forKey: Self.minuteKey) as? Int ?? Self.defaultMinute, 0...59)
  }

  // MARK: - 설정

  /// 켜거나 끈다. 켜는 때 권한이 아직 정해지지 않았으면 시스템 권한 창을 띄운다. 끄면 자기 알림을 모두 지운다.
  func setEnabled(_ enabled: Bool) async {
    isEnabled = enabled
    defaults.set(enabled, forKey: Self.enabledKey)
    if enabled, await center.authorization() == .notDetermined {
      _ = await center.requestAuthorization()
    }
    await refresh()
  }

  /// 알림 시각을 바꾼다. 범위를 벗어난 값은 가장 가까운 값으로 맞춘다.
  func setTime(hour: Int, minute: Int) async {
    self.hour = Self.clamped(hour, 0...23)
    self.minute = Self.clamped(minute, 0...59)
    defaults.set(self.hour, forKey: Self.hourKey)
    defaults.set(self.minute, forKey: Self.minuteKey)
    await refresh()
  }

  // MARK: - 다시 계산

  /// 설정과 저장소에 맞춰 알림을 다시 건다. 앱을 켤 때, 앞으로 나올 때, 로컬 변경과 동기화가 끝난 뒤에 부른다.
  func refresh() async {
    if isRefreshing {
      needsAnotherRefresh = true
      return
    }
    isRefreshing = true
    repeat {
      needsAnotherRefresh = false
      await recompute()
    } while needsAnotherRefresh
    isRefreshing = false
  }

  /// 지금의 설정으로 한 번 계산한다. 도는 사이 설정이 바뀌면 `refresh()`가 한 번 더 부른다.
  private func recompute() async {
    let scheduler = NotificationScheduler(center: center)
    guard isEnabled else {
      await scheduler.removeAll()
      return
    }
    let time = (hour: hour, minute: minute)

    let status = await center.authorization()
    permission = status
    guard status == .authorized else {
      await scheduler.removeAll()
      return
    }

    // 저장소를 읽지 못하면 걸려 있는 알림을 그대로 둔다(다음 재계산이 다시 시도한다).
    guard let all = try? await store.fetchAll() else { return }
    let current = now()
    let today = CalendarDate.today(in: .current, now: current)
    let collected = DailySummaryCollector.collect(from: today, days: Self.windowDays, all: all)
    let plan = DailySummaryPlanner.plan(
      from: today, days: Self.windowDays, time: time, summaries: collected.summaries, titles: collected.titles)
    await scheduler.reschedule(plan, now: current, calendar: .current)
  }

  private static func clamped(_ value: Int, _ range: ClosedRange<Int>) -> Int {
    min(max(value, range.lowerBound), range.upperBound)
  }
}

private struct RefreshesMorningNotifications: ViewModifier {
  let model: MorningNotificationModel
  @Environment(\.scenePhase) private var scenePhase

  func body(content: Content) -> some View {
    content
      // 앱을 켤 때와, 앞으로 나올 때(시스템 설정에서 권한을 바꿨거나 날짜가 넘어갔을 수 있다).
      .task { await model.refresh() }
      .onChange(of: scenePhase) {
        if scenePhase == .active { Task { await model.refresh() } }
      }
  }
}

extension View {
  /// 앱을 켜고 앞으로 나올 때마다 아침 알림을 다시 계산한다.
  func refreshesMorningNotifications(_ model: MorningNotificationModel) -> some View {
    modifier(RefreshesMorningNotifications(model: model))
  }
}
