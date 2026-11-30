import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

@MainActor
@Suite struct SettingsViewModelTests {
  private let day = CalendarDate(year: 2026, month: 12, day: 1)

  private func makeModel(
    connection: FakeSyncConnection = FakeSyncConnection(), clock: ManualClock = ManualClock()
  ) throws -> (model: SettingsViewModel, environment: AppEnvironment, scheduler: SyncScheduler) {
    let environment = try AppEnvironment(mode: .test)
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

  // MARK: - 로그인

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
