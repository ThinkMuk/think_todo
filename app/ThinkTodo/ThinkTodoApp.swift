import SwiftUI

@main
struct ThinkTodoApp: App {
  /// 저장소를 열지 못하면 앱을 죽이지 않고 오류 화면을 보인다. 동기화 스케줄러는 앱에 하나만 둔다.
  private let startup: Result<(environment: AppEnvironment, scheduler: SyncScheduler), any Error>

  init() {
    startup = Result {
      let environment = try AppEnvironment()
      return (environment, SyncScheduler(connection: EnvironmentSyncConnection(environment)))
    }
  }

  var body: some Scene {
    #if os(macOS)
      // 창이 하나뿐이다. `WindowGroup`은 창을 더 열 수 있어 창마다 동기화와 화면 상태가 따로 생긴다.
      Window("ThinkTodo", id: "main") { content }
    #else
      WindowGroup { content }
    #endif
  }

  private var content: some View {
    Group {
      switch startup {
      case .success(let services):
        RootView(environment: services.environment, scheduler: services.scheduler)
          .environment(services.environment)
      case .failure(let error):
        StartupErrorView(error: error, storePath: SharedStoreLocation.url.path)
      }
    }
    .preferredColorScheme(DesignTokens.colorScheme)
    .tint(DesignTokens.accent)
  }
}
