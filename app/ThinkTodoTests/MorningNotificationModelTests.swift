import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 첫 `pendingIdentifiers()` 호출을 붙들어, 재계산이 도는 사이에 들어온 요청을 볼 수 있게 하는 문.
private actor Gate {
  private var armed = false
  private var hasEntered = false
  private var entered: CheckedContinuation<Void, Never>?
  private var held: CheckedContinuation<Void, Never>?

  func arm() { armed = true }

  func pass() async {
    guard armed else { return }
    armed = false
    hasEntered = true
    entered?.resume()
    entered = nil
    await withCheckedContinuation { held = $0 }
  }

  func waitUntilEntered() async {
    if hasEntered { return }
    await withCheckedContinuation { entered = $0 }
  }

  func release() {
    held?.resume()
    held = nil
  }
}

/// 가짜 센터를 감싸 `pendingIdentifiers()`만 문에 건다.
private struct GatedCenter: NotificationCenterClient {
  let base: InMemoryNotificationCenter
  let gate: Gate

  func authorization() async -> NotificationAuthorization { await base.authorization() }
  func requestAuthorization() async -> Bool { await base.requestAuthorization() }
  func pendingIdentifiers() async -> [String] {
    await gate.pass()
    return await base.pendingIdentifiers()
  }
  func removePending(identifiers: [String]) async { await base.removePending(identifiers: identifiers) }
  func add(_ notification: PlannedNotification) async { await base.add(notification) }
}

@MainActor
@Suite struct MorningNotificationModelTests {
  /// 12월 1일 오전 7시(현재 시간대). 기본 알림 시각 8시보다 이르다.
  private let now = Calendar(identifier: .gregorian)
    .date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 7, minute: 0))!
  private let today = CalendarDate(year: 2026, month: 12, day: 1)

  private struct Fixture {
    let model: MorningNotificationModel
    let environment: AppEnvironment
    let center: InMemoryNotificationCenter
    let defaults: UserDefaults
    let suiteName: String

    func cleanUp() { defaults.removePersistentDomain(forName: suiteName) }
  }

  private func makeFixture(
    center: InMemoryNotificationCenter = InMemoryNotificationCenter(),
    suiteName: String = "MorningNotificationModelTests-\(UUID().uuidString)",
    gate: Gate? = nil
  ) throws -> Fixture {
    let environment = try AppEnvironment(mode: .test)
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    let client: any NotificationCenterClient
    if let gate {
      client = GatedCenter(base: center, gate: gate)
    } else {
      client = center
    }
    let now = now
    let model = MorningNotificationModel(
      store: environment.store, center: client, defaults: defaults, now: { now })
    return Fixture(
      model: model, environment: environment, center: center, defaults: defaults, suiteName: suiteName)
  }

  // MARK: - 기본값과 저장

  @Test func startsOffAtEightAndTouchesNothing() async throws {
    let fixture = try makeFixture()
    defer { fixture.cleanUp() }
    _ = try await fixture.environment.service.addTodo(title: "빨래", date: today, categoryId: nil)
    await fixture.center.seedPending(identifier: "other-reminder")

    await fixture.model.refresh()  // 앱 시작 경로가 부르는 것

    #expect(!fixture.model.isEnabled)
    #expect(fixture.model.hour == 8)
    #expect(fixture.model.minute == 0)
    #expect(await fixture.center.requestCount == 0, "시작 경로는 권한을 묻지 않는다")
    #expect(await fixture.center.pendingIdentifiers() == ["other-reminder"], "꺼져 있으면 아무것도 걸지 않는다")
  }

  @Test func settingsPersistAcrossModels() async throws {
    let fixture = try makeFixture()
    defer { fixture.cleanUp() }
    await fixture.model.setEnabled(true)
    await fixture.model.setTime(hour: 6, minute: 45)

    let again = try makeFixture(suiteName: fixture.suiteName)
    #expect(again.model.isEnabled)
    #expect(again.model.hour == 6)
    #expect(again.model.minute == 45)
  }

  @Test func timeOutsideTheClockIsClamped() async throws {
    let fixture = try makeFixture()
    defer { fixture.cleanUp() }
    await fixture.model.setTime(hour: 30, minute: -5)
    #expect(fixture.model.hour == 23)
    #expect(fixture.model.minute == 0)
  }

  // MARK: - 켜기

  @Test func enablingAsksPermissionOnceThenSchedules() async throws {
    let fixture = try makeFixture()
    defer { fixture.cleanUp() }
    _ = try await fixture.environment.service.addTodo(title: "빨래", date: today, categoryId: nil)
    _ = try await fixture.environment.service.addTodo(
      title: "청소", date: today.adding(days: 1), categoryId: nil)

    await fixture.model.setEnabled(true)

    #expect(fixture.model.isEnabled)
    #expect(fixture.model.permission == .authorized)
    #expect(!fixture.model.permissionMissing)
    #expect(await fixture.center.requestCount == 1)
    let scheduled = await fixture.center.notifications.sorted { $0.date < $1.date }
    #expect(scheduled.map(\.identifier) == ["daily-summary-2026-12-01", "daily-summary-2026-12-02"])
    #expect(scheduled.map(\.body) == ["오늘 할 일 1개: 빨래", "오늘 할 일 1개: 청소"])
    #expect(scheduled.allSatisfy { $0.hour == 8 && $0.minute == 0 })

    await fixture.model.refresh()
    #expect(await fixture.center.requestCount == 1, "다시 계산해도 묻지 않는다")
  }

  @Test func deniedPermissionKeepsToggleOnShowsHintAndSchedulesNothing() async throws {
    let center = InMemoryNotificationCenter(authorization: .denied)
    let fixture = try makeFixture(center: center)
    defer { fixture.cleanUp() }
    _ = try await fixture.environment.service.addTodo(title: "빨래", date: today, categoryId: nil)

    await fixture.model.setEnabled(true)

    #expect(fixture.model.isEnabled)
    #expect(fixture.model.permission == .denied)
    #expect(fixture.model.permissionMissing)
    #expect(await center.requestCount == 0, "이미 거부된 권한은 다시 묻지 않는다(시스템이 창을 띄우지 않는다)")
    #expect(await center.pendingIdentifiers().isEmpty)
  }

  @Test func refusingTheSystemPromptSchedulesNothing() async throws {
    let center = InMemoryNotificationCenter(grantsOnRequest: false)
    let fixture = try makeFixture(center: center)
    defer { fixture.cleanUp() }
    _ = try await fixture.environment.service.addTodo(title: "빨래", date: today, categoryId: nil)

    await fixture.model.setEnabled(true)

    #expect(await center.requestCount == 1)
    #expect(fixture.model.permissionMissing)
    #expect(await center.pendingIdentifiers().isEmpty)
  }

  @Test func permissionGrantedLaterIsPickedUpOnNextRefresh() async throws {
    let center = InMemoryNotificationCenter(authorization: .denied)
    let fixture = try makeFixture(center: center)
    defer { fixture.cleanUp() }
    _ = try await fixture.environment.service.addTodo(title: "빨래", date: today, categoryId: nil)
    await fixture.model.setEnabled(true)
    #expect(fixture.model.permissionMissing)

    await center.setAuthorization(.authorized)  // 사용자가 시스템 설정에서 허용하고 돌아왔다
    await fixture.model.refresh()

    #expect(!fixture.model.permissionMissing)
    #expect(await center.pendingIdentifiers() == ["daily-summary-2026-12-01"])
  }

  @Test func hintIsHiddenUntilPermissionHasBeenRead() throws {
    let fixture = try makeFixture()
    defer { fixture.cleanUp() }
    #expect(fixture.model.permission == nil)
    #expect(!fixture.model.permissionMissing)
  }

  // MARK: - 끄기와 시각 변경

  @Test func disablingRemovesOwnNotificationsAndKeepsOthers() async throws {
    let fixture = try makeFixture()
    defer { fixture.cleanUp() }
    _ = try await fixture.environment.service.addTodo(title: "빨래", date: today, categoryId: nil)
    await fixture.center.seedPending(identifier: "other-reminder")
    await fixture.model.setEnabled(true)
    #expect(await fixture.center.pendingIdentifiers().count == 2)

    await fixture.model.setEnabled(false)

    #expect(!fixture.model.isEnabled)
    #expect(await fixture.center.pendingIdentifiers() == ["other-reminder"])
  }

  @Test func changingTheTimeReschedules() async throws {
    let fixture = try makeFixture()
    defer { fixture.cleanUp() }
    _ = try await fixture.environment.service.addTodo(title: "빨래", date: today, categoryId: nil)
    await fixture.model.setEnabled(true)

    await fixture.model.setTime(hour: 9, minute: 30)

    let scheduled = await fixture.center.notifications
    #expect(scheduled.count == 1)
    #expect(scheduled.first?.hour == 9)
    #expect(scheduled.first?.minute == 30)
  }

  @Test func timeAlreadyPassedTodaySkipsTodayOnly() async throws {
    let fixture = try makeFixture()
    defer { fixture.cleanUp() }
    _ = try await fixture.environment.service.addTodo(title: "오늘 일", date: today, categoryId: nil)
    _ = try await fixture.environment.service.addTodo(
      title: "내일 일", date: today.adding(days: 1), categoryId: nil)
    await fixture.model.setEnabled(true)

    await fixture.model.setTime(hour: 6, minute: 59)  // 지금(7시)보다 이르다

    #expect(await fixture.center.pendingIdentifiers() == ["daily-summary-2026-12-02"])
  }

  // MARK: - 연달아 불릴 때

  @Test func refreshCalledWhileRunningRunsAgainWithTheLatestData() async throws {
    let center = InMemoryNotificationCenter()
    let gate = Gate()
    let fixture = try makeFixture(center: center, gate: gate)
    defer { fixture.cleanUp() }
    let service = fixture.environment.service
    _ = try await service.addTodo(title: "하나", date: today, categoryId: nil)
    await fixture.model.setEnabled(true)
    await gate.arm()

    let first = Task { await fixture.model.refresh() }
    await gate.waitUntilEntered()  // 첫 재계산이 센터를 읽다가 멈춰 있다
    _ = try await service.addTodo(title: "둘", date: today, categoryId: nil)
    await fixture.model.refresh()  // 도는 중이라 바로 돌아온다(한 번 더 돌도록 표시만 남긴다)
    await gate.release()
    await first.value

    #expect(await center.notifications.map(\.body) == ["오늘 할 일 2개: 하나, 둘"])
  }

  @Test func disablingWhileRefreshingEndsWithNothingScheduled() async throws {
    let center = InMemoryNotificationCenter()
    let gate = Gate()
    let fixture = try makeFixture(center: center, gate: gate)
    defer { fixture.cleanUp() }
    _ = try await fixture.environment.service.addTodo(title: "하나", date: today, categoryId: nil)
    await fixture.model.setEnabled(true)
    await gate.arm()

    let running = Task { await fixture.model.refresh() }
    await gate.waitUntilEntered()
    await fixture.model.setEnabled(false)  // 돌던 재계산이 끝난 뒤 한 번 더 돌아 지운다
    await gate.release()
    await running.value

    #expect(await center.pendingIdentifiers().isEmpty)
  }

  // MARK: - 조립

  @Test func testModeUsesTheFakeCenter() throws {
    let environment = try AppEnvironment(mode: .test)
    #expect(environment.notificationCenter is InMemoryNotificationCenter)
  }

  @Test func centerChoiceFollowsTheMode() {
    #expect(AppEnvironment.makeNotificationCenter(for: .test, processEnvironment: [:]) is InMemoryNotificationCenter)
    #expect(
      AppEnvironment.makeNotificationCenter(for: .persistent, processEnvironment: [:])
        is SystemNotificationCenter)
    #expect(
      AppEnvironment.makeNotificationCenter(for: .inMemory, processEnvironment: [:])
        is SystemNotificationCenter)
    // 어떤 모드로 만들어도 XCTest 아래에서는 실제 센터를 쓰지 않는다.
    #expect(
      AppEnvironment.makeNotificationCenter(
        for: .persistent, processEnvironment: ["XCTestConfigurationFilePath": "/tmp/x"])
        is InMemoryNotificationCenter)
  }

  /// 화면 확인용 격리 실행은 실제 설정·알림·네트워크에 닿지 않는다.
  @Test func isolatedModeTouchesNothingReal() async throws {
    #expect(AppEnvironment.Mode.detected(environment: [:], arguments: ["app", "-ThinkTodoIsolated"]) == .isolated)
    // 메모리 저장소 인자와 같이 줘도 격리가 이긴다.
    #expect(
      AppEnvironment.Mode.detected(environment: [:], arguments: ["app", "-ThinkTodoInMemory", "-ThinkTodoIsolated"])
        == .isolated)
    #expect(AppEnvironment.Mode.detected(environment: [:], arguments: ["app", "-ThinkTodoInMemory"]) == .inMemory)
    #expect(
      AppEnvironment.makeNotificationCenter(for: .isolated, processEnvironment: [:]) is InMemoryNotificationCenter)

    // 넘겨받은 설정에 서버 주소가 있어도 읽지 않는다.
    let suiteName = "ThinkTodoTests-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    defaults.set("http://example.invalid:8080", forKey: AppEnvironment.serverURLKey)
    let environment = try AppEnvironment(mode: .isolated, defaults: defaults)
    await environment.ready()
    #expect(environment.storeURL == nil)
    #expect(environment.serverURL == nil)
    #expect(environment.sync == nil)
    #expect(environment.hasAPIKey == false)
  }

  /// 실제 프로세스 환경으로 본다: macOS 테스트는 호스트 앱 프로세스 안에서 돌고, 호스트 앱도 이 환경을 본다.
  @Test func testHostProcessNeverGetsTheSystemCenter() {
    #expect(AppEnvironment.Mode.detected() == .test)
    #expect(AppEnvironment.makeNotificationCenter(for: .persistent) is InMemoryNotificationCenter)
    #expect(AppEnvironment.makeNotificationCenter(for: .inMemory) is InMemoryNotificationCenter)
  }

  // MARK: - 트리거(SyncScheduler)

  @Test func schedulerReportsLocalChangesAndFinishedRunsButNotSkippedOnes() async {
    let connection = FakeSyncConnection()
    let clock = ManualClock()
    let counter = Counter()
    let scheduler = SyncScheduler(
      connection: connection, timing: .init(sleep: { try await clock.sleep(for: $0) }),
      onDataChanged: { counter.value += 1 })

    scheduler.localChangeHappened()
    scheduler.localChangeHappened()  // 2초 창 안의 변경도 각각 알린다
    #expect(counter.value == 2)
    await clock.advance(by: .seconds(2))  // 창이 닫히며 동기화가 한 번 돈다
    #expect(connection.runCount == 1)
    #expect(counter.value == 3, "끝난 실행도 알린다")

    connection.attempts = [.skipped]
    scheduler.syncNow()
    await settle()
    #expect(connection.runCount == 2)
    #expect(counter.value == 3, "엔진이 돌지 않은 실행은 알리지 않는다")
  }

  @Test func schedulerWithoutHandlerStillWorks() async {
    let connection = FakeSyncConnection()
    let scheduler = SyncScheduler(connection: connection)
    scheduler.localChangeHappened()
    scheduler.syncNow()
    await settle()
    #expect(connection.runCount == 1)
  }
}
