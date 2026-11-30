import SwiftUI

struct RootView: View {
  @State private var model: DayViewModel
  @State private var month: MonthViewModel
  @State private var manage: ManageViewModel
  @State private var settings: SettingsViewModel
  /// 앱이 하나만 만들어 넣어 준다. 창이 다시 만들어져도 동기화 상태와 주기 작업은 하나다.
  private let scheduler: SyncScheduler
  @Environment(\.scenePhase) private var scenePhase

  init(environment: AppEnvironment, scheduler: SyncScheduler) {
    self.scheduler = scheduler
    // 로컬 저장소를 바꾸는 쓰기가 성공한 뒤의 신호는 여기 한 곳에서 정한다: 동기화 예약(2초 모았다가 한 번).
    // 쓰기를 하는 하루 화면과 관리 화면이 같은 것을 받는다. 달력은 읽기만 해서 받지 않는다.
    let onLocalChange: @MainActor () -> Void = { scheduler.localChangeHappened() }
    _model = State(initialValue: DayViewModel(service: environment.service, onLocalChange: onLocalChange))
    _month = State(initialValue: MonthViewModel(service: environment.service))
    _manage = State(initialValue: ManageViewModel(service: environment.service, onLocalChange: onLocalChange))
    _settings = State(initialValue: SettingsViewModel(environment: environment, scheduler: scheduler))
  }

  var body: some View {
    DayView(model: model, month: month, manage: manage, settings: settings)
      // 서버가 토큰을 거절하면 로그인 화면을 띄운다. 서버 주소가 없거나 아직 로그인하지 않은 것은 여기로 오지 않는다.
      .sheet(
        isPresented: Binding(
          get: { scheduler.loginRequested }, set: { if !$0 { scheduler.dismissLoginRequest() } })
      ) {
        NavigationStack { LoginView(model: settings) }
      }
      // `initial: true`: 처음 뜰 때의 `.active`도 같은 곳으로 온다(따로 `.task`를 두면 앞으로 나옴 신호가 두 번 간다).
      .onChange(of: scenePhase, initial: true) { _, phase in
        switch phase {
        case .active: scheduler.appBecameActive()
        case .background: scheduler.appEnteredBackground()
        default: break
        }
      }
      // 동기화가 서버에서 받아 오면 화면들이 저장소를 다시 읽는다. 하루 화면의 `.task`는 처음 한 번만 읽는다.
      .task { await scheduler.reloadScreensOnFinishedRuns(day: model, month: month, manage: manage) }
  }
}

#Preview {
  // 메모리 저장소라 열기가 실패하지 않는다.
  let environment = try! AppEnvironment(mode: .test)
  return RootView(environment: environment, scheduler: SyncScheduler(connection: EnvironmentSyncConnection(environment)))
}
