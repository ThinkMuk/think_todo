import Testing
import ThinkTodoCore

@testable import ThinkTodo

@MainActor
@Suite struct AppSmokeTests {
  /// 테스트 중에는 메모리 저장소로 조립되고, 서버 연결(auth/sync)이 없다.
  @Test func environmentAssemblesInMemoryDuringTests() async throws {
    let environment = try AppEnvironment()
    #expect(environment.mode == .test)
    #expect(environment.storeURL == nil)
    #expect(environment.serverURL == nil)
    #expect(environment.auth == nil)
    #expect(environment.sync == nil)

    let snapshot = try await environment.service.day(CalendarDate("2026-12-01")!)
    #expect(snapshot.totalCount == 0)
  }
}
