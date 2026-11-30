import SwiftUI

struct RootView: View {
  @State private var model: DayViewModel
  @State private var month: MonthViewModel
  @State private var manage: ManageViewModel
  @State private var settings: SettingsViewModel
  @State private var scheduler: SyncScheduler
  @Environment(\.scenePhase) private var scenePhase

  init(environment: AppEnvironment) {
    let scheduler = SyncScheduler(connection: EnvironmentSyncConnection(environment))
    // 로컬 저장소를 바꾸는 쓰기가 성공한 뒤의 신호는 여기 한 곳에서 정한다: 동기화 예약(2초 모았다가 한 번).
    // 쓰기를 하는 하루 화면과 관리 화면이 같은 것을 받는다. 달력은 읽기만 해서 받지 않는다.
    let onLocalChange: @MainActor () -> Void = { scheduler.localChangeHappened() }
    _scheduler = State(initialValue: scheduler)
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
      // 처음 뜰 때의 `.active`는 `onChange`로 오지 않는다.
      .task { if scenePhase == .active { scheduler.appBecameActive() } }
      .onChange(of: scenePhase) { _, phase in
        switch phase {
        case .active: scheduler.appBecameActive()
        case .background: scheduler.appEnteredBackground()
        default: break
        }
      }
  }
}

#Preview {
  // 메모리 저장소라 열기가 실패하지 않는다.
  RootView(environment: try! AppEnvironment(mode: .test))
}
