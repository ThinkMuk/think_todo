import SwiftUI

@main
struct ThinkTodoApp: App {
  /// 저장소를 열지 못하면 앱을 죽이지 않고 오류 화면을 보인다.
  private let environment: Result<AppEnvironment, any Error>

  init() {
    environment = Result { try AppEnvironment() }
  }

  var body: some Scene {
    WindowGroup {
      Group {
        switch environment {
        case .success(let environment):
          RootView(environment: environment).environment(environment)
        case .failure(let error):
          StartupErrorView(error: error, storePath: SharedStoreLocation.url.path)
        }
      }
      .preferredColorScheme(DesignTokens.colorScheme)
      .tint(DesignTokens.accent)
    }
  }
}
