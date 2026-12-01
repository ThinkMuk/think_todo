import SwiftUI

#if os(iOS)
  import WidgetKit
#endif

@main
struct ThinkTodoApp: App {
  /// 저장소를 열지 못하면 앱을 죽이지 않고 오류 화면을 보인다. 동기화 스케줄러는 앱에 하나만 둔다.
  private let startup: Result<(environment: AppEnvironment, scheduler: SyncScheduler), any Error>

  init() {
    startup = Result {
      let environment = try AppEnvironment()
      // 로컬 변경과 동기화 실행 끝마다 아침 알림을 다시 계산하고 위젯을 다시 그리게 한다(연달아 와도 모델이 한 번씩 순서대로 돈다).
      // 위젯은 iOS에만 있다(macOS는 WidgetKit을 링크하지 않는다). 테스트 모드는 위젯을 건드리지 않는다.
      let notifications = environment.notifications
      let scheduler = SyncScheduler(
        connection: EnvironmentSyncConnection(environment),
        onDataChanged: {
          Task { await notifications.refresh() }
          #if os(iOS)
            if environment.mode != .test, environment.mode != .isolated { WidgetCenter.shared.reloadAllTimelines() }
          #endif
        })
      return (environment, scheduler)
    }
  }

  /// "빠른 메모 열기" 요청. 딥링크와 맥의 ⌘N이 같은 값을 켜고, 루트(`PhoneRoot`, `MacRoot`)가 받자마자 끈다(`AddRequest`).
  @State private var addRequested = false

  var body: some Scene {
    #if os(macOS)
      // 창이 하나뿐이다. `WindowGroup`은 창을 더 열 수 있어 창마다 동기화와 화면 상태가 따로 생긴다.
      Window("ThinkTodo", id: "main") { content }
        .commands {
          // 파일 메뉴의 "새로 만들기" 자리를 "새 할 일"로 바꾼다(창이 하나뿐이라 새 창 항목은 필요 없다). 빠른 메모를 연다.
          CommandGroup(replacing: .newItem) {
            Button("새 할 일") { addRequested = true }
              .keyboardShortcut("n")
          }
        }
    #else
      WindowGroup { content }
    #endif
  }

  private var content: some View {
    Group {
      switch startup {
      case .success(let services):
        RootView(environment: services.environment, scheduler: services.scheduler, addRequest: $addRequested)
          .environment(services.environment)
          .refreshesMorningNotifications(services.environment.notifications)
        #if DEBUG
          // 실행 인자 `-seedDemo`이고 저장소가 비었으면 스크린샷용 데모 데이터를 넣은 뒤에 화면을 만든다.
          .seedsDemoDataOnRequest(services.environment)
        #endif
      case .failure(let error):
        StartupErrorView(error: error, storePath: SharedStoreLocation.url.path)
      }
    }
    .preferredColorScheme(DesignTokens.colorScheme)
    .tint(DesignTokens.Palette.navTint)
    #if DEBUG
      // 실행 인자 `-gallery [섹션]`이면 앱 대신 디자인 갤러리를 띄운다.
      .launchesGalleryOnRequest()
    #endif
  }
}
