import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@MainActor
@Suite struct SettingsViewModelTests {
  private let day = CalendarDate(year: 2026, month: 12, day: 1)

  private func makeModel(
    connection: any SyncConnection = FakeSyncConnection(), clock: ManualClock = ManualClock(),
    environment: AppEnvironment? = nil
  ) throws -> (model: SettingsViewModel, environment: AppEnvironment, scheduler: SyncScheduler) {
    let environment = try environment ?? AppEnvironment(mode: .test)
    let scheduler = SyncScheduler(connection: connection, timing: .init(sleep: { try await clock.sleep(for: $0) }))
    return (SettingsViewModel(environment: environment, scheduler: scheduler), environment, scheduler)
  }

  // MARK: - 올리지 못한 변경

  @Test func unsyncedCountFollowsPendingRecords() async throws {
    let (model, environment, _) = try makeModel()
    #expect(model.unsyncedCount == nil, "읽기 전에는 모른다")

    await model.refresh()
    #expect(model.unsyncedCount == 0)

    _ = try await environment.service.addTodo(title: "빨래", date: day, categoryId: nil)
    _ = try await environment.service.addTodo(title: "청소", date: day, categoryId: nil)
    await model.refresh()
    #expect(model.unsyncedCount == 2)

    try await environment.store.markPushed(try await environment.store.pending(limit: 500))
    await model.refresh()
    #expect(model.unsyncedCount == 0)
  }

  // MARK: - 마지막 동기화 시각

  @Test func lastSyncedTextShowsNeverOrTheTime() throws {
    #expect(SettingsViewModel.lastSyncedText(nil) == "동기화한 적 없음")

    var parts = DateComponents(year: 2026, month: 11, day: 30, hour: 15, minute: 5)
    parts.calendar = Calendar(identifier: .gregorian)
    let date = try #require(parts.date)
    let text = SettingsViewModel.lastSyncedText(date)
    #expect(text.contains("11월 30일"), "\(text)")
    #expect(text.contains("5"), "\(text)")
  }

  @Test func modelShowsTheSchedulersLastSyncAndRejection() async throws {
    let connection = FakeSyncConnection()
    connection.attempts = [.finished(.synced), .finished(.pushRejected)]
    let (model, _, scheduler) = try makeModel(connection: connection)
    #expect(model.lastSyncedText == "동기화한 적 없음")
    #expect(!model.hasRejectedChanges)

    scheduler.syncNow()
    await settle()
    #expect(model.lastSyncedText != "동기화한 적 없음")
    #expect(!model.hasRejectedChanges)

    scheduler.syncNow()
    await settle()
    #expect(model.hasRejectedChanges)
  }

  // MARK: - 서버 주소

  @Test func savingServerKeepsOnlyTheOrigin() async throws {
    let (model, environment, _) = try makeModel()
    #expect(model.serverText == "")
    #expect(!model.hasServer)

    model.serverText = "  http://127.0.0.1:8080/api/v1  "
    await model.saveServer()

    #expect(environment.serverURL == URL(string: "http://127.0.0.1:8080"))
    #expect(model.serverText == "http://127.0.0.1:8080")
    #expect(model.hasServer)
    #expect(model.errorMessage == nil)
  }

  @Test func savingServerWithoutSchemeIsRejected() async throws {
    let (model, environment, _) = try makeModel()

    model.serverText = "192.168.0.2:8080"
    await model.saveServer()

    #expect(environment.serverURL == nil)
    #expect(model.errorMessage != nil)
  }

  @Test func emptyServerDisconnectsFromTheServer() async throws {
    let (model, environment, _) = try makeModel()
    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()
    #expect(environment.serverURL != nil)

    model.serverText = "   "
    await model.saveServer()

    #expect(environment.serverURL == nil)
    #expect(!model.hasServer)
    #expect(model.errorMessage == nil)
  }

  @Test func savingAChangedServerStartsANewSession() async throws {
    let (model, _, scheduler) = try makeModel()
    let before = scheduler.sessionGeneration

    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()

    #expect(scheduler.sessionGeneration != before, "주소를 바꾸는 사이 끝난 옛 서버의 401이 새 연결을 건드리지 않는다")
  }

  // MARK: - 받은 위치

  /// 서버에서 7번까지 받았고 올리지 못한 할 일이 하나 있는 환경과, 그 위의 설정 모델.
  private func makeSyncedModel() async throws -> (model: SettingsViewModel, environment: AppEnvironment) {
    let environment = try AppEnvironment(mode: .test)
    let (model, _, _) = try makeModel(connection: EnvironmentSyncConnection(environment), environment: environment)
    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()
    _ = try await environment.service.addTodo(title: "빨래", date: day, categoryId: nil)
    try await environment.store.setLastPulledSeq(7)
    return (model, environment)
  }

  @Test func savingAChangedServerResetsThePullPositionAndKeepsLocalData() async throws {
    let (model, environment) = try await makeSyncedModel()

    model.serverText = "http://192.168.0.2:8080"
    await model.saveServer()

    #expect(try await environment.store.lastPulledSeq() == 0)
    #expect(try await environment.store.pending(limit: 100).todos.count == 1, "올리지 못한 변경은 그대로 둔다")
  }

  @Test func savingTheSameServerKeepsThePullPosition() async throws {
    let (model, environment) = try await makeSyncedModel()

    model.serverText = "http://127.0.0.1:8080/api/v1"
    await model.saveServer()

    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func aRejectedServerAddressKeepsThePullPosition() async throws {
    let (model, environment) = try await makeSyncedModel()

    model.serverText = "192.168.0.2:8080"
    await model.saveServer()

    #expect(model.errorMessage != nil)
    #expect(try await environment.store.lastPulledSeq() == 7)
  }

  @Test func emptyServerResetsThePullPosition() async throws {
    let (model, environment) = try await makeSyncedModel()

    model.serverText = "   "
    await model.saveServer()

    #expect(try await environment.store.lastPulledSeq() == 0)
  }

  @Test func logoutResetsThePullPositionAndKeepsLocalData() async throws {
    let (model, environment) = try await makeSyncedModel()

    await model.logout()

    #expect(try await environment.store.lastPulledSeq() == 0)
    #expect(try await environment.store.pending(limit: 100).todos.count == 1, "올리지 못한 변경은 그대로 둔다")
    #expect(model.unsyncedCount == 1)
  }

  @Test func twoSavesAtOnceRunOnlyOnce() async throws {
    // 엔터와 저장 버튼이 거의 동시에 눌려도 주소 바꾸기는 한 번만 돈다.
    let tokenStore = CountingTokenStore()
    let environment = try AppEnvironment(mode: .test, tokenStore: tokenStore)
    let (model, _, _) = try makeModel(environment: environment)
    model.serverText = "http://127.0.0.1:8080"

    async let first: Void = model.saveServer()
    async let second: Void = model.saveServer()
    _ = await (first, second)

    #expect(await tokenStore.saveCount == 1)
    #expect(!model.isSavingServer)
    #expect(environment.serverURL == URL(string: "http://127.0.0.1:8080"))
  }

  // MARK: - 로그인

  @Test func successfulLoginStartsANewSessionAndSyncs() async throws {
    let connection = FakeSyncConnection()
    let environment = try AppEnvironment(mode: .test, transport: ScriptedTransport())
    let (model, _, scheduler) = try makeModel(connection: connection, environment: environment)
    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()
    let before = scheduler.sessionGeneration

    #expect(await model.login(username: "me", password: "secret"))
    await settle()

    #expect(model.isLoggedIn)
    #expect(scheduler.sessionGeneration != before, "로그인 전에 시작한 실행의 401이 새 세션을 지우지 않는다")
    #expect(connection.runCount == 1)
  }

  @Test func logoutGoesThroughTheScheduler() async throws {
    let connection = FakeSyncConnection()
    let (model, _, scheduler) = try makeModel(connection: connection)
    let before = scheduler.sessionGeneration

    await model.logout()

    #expect(connection.logoutCount == 1)
    #expect(scheduler.sessionGeneration != before)
  }

  @Test func loginWithoutServerExplainsWhy() async throws {
    let (model, _, _) = try makeModel()

    let succeeded = await model.login(username: "me", password: "secret")

    #expect(!succeeded)
    #expect(model.errorMessage != nil)
    #expect(!model.isLoggedIn)
  }

  @Test func loginFailureWhileOfflineShowsConnectionMessage() async throws {
    let (model, _, _) = try makeModel()
    model.serverText = "http://127.0.0.1:8080"
    await model.saveServer()

    // 테스트 환경은 어떤 요청도 밖으로 내보내지 않는다(연결 실패).
    let succeeded = await model.login(username: "me", password: "secret")

    #expect(!succeeded)
    #expect(model.errorMessage?.contains("연결") == true, "\(model.errorMessage ?? "nil")")
    #expect(!model.isLoggedIn)
  }
}
