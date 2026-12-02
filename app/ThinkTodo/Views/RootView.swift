import SwiftUI
import ThinkTodoCore

struct RootView: View {
  /// 하루·달력·관리·설정 뷰모델을 한 곳에서 조립한 것. 쓰기 신호와 다시 읽기는 여기서 이어진다.
  @State private var screens: AppScreens
  /// 앱이 하나만 만들어 넣어 준다. 창이 다시 만들어져도 동기화 상태와 주기 작업은 하나다.
  private let scheduler: SyncScheduler
  @Environment(\.scenePhase) private var scenePhase
  /// "빠른 메모 열기" 요청. 딥링크(`thinktodo://add`)가 켜고, 맥에서는 앱 메뉴의 ⌘N도 같은 값을 켠다(앱이 들고 있다).
  /// 받는 쪽이 받자마자 끈다(`AddRequest`): 오늘 탭으로 옮겨 빠른 메모를 여는 일은 각 루트(`PhoneRoot`, `MacRoot`)가 한다.
  private let addRequest: Binding<Bool>
  /// "이 날 열기" 요청. 딥링크(`thinktodo://day/<날짜>`)가 채운다. 앱 메뉴 같은 다른 출처가 없어 여기서 들고 있다.
  /// 받는 쪽이 받자마자 비운다(`DayRequest`): 달력에서 그 날을 고르고 그 달을 보이는 일은 각 루트가 한다.
  /// 앱이 꺼져 있다가 위젯으로 열린 경우에도 받는 쪽이 뜰 때 이 값을 읽는다.
  @State private var dayRequest: CalendarDate?

  init(environment: AppEnvironment, scheduler: SyncScheduler, addRequest: Binding<Bool>) {
    self.scheduler = scheduler
    self.addRequest = addRequest
    _screens = State(initialValue: AppScreens(environment: environment, scheduler: scheduler))
  }

  var body: some View {
    root
      .environment(\.addFocusRequest, addRequest)
      .environment(\.dayRequest, $dayRequest)
      // `thinktodo://add`와 `thinktodo://day/<날짜>`만 받는다. 다른 주소는 `AppDeepLink`가 걸러 아무 일도 하지 않는다.
      .onOpenURL { url in
        switch AppDeepLink(url: url) {
        case .add: addRequest.wrappedValue = true
        case .day(let date): dayRequest = date
        case nil: break
        }
      }
      // `initial: true`: 처음 뜰 때의 `.active`도 같은 곳으로 온다(따로 `.task`를 두면 앞으로 나옴 신호가 두 번 간다).
      // 앞으로 나올 때마다 화면들이 저장소를 다시 읽는다(날짜가 바뀌었으면 오늘 탭도 옮긴다). 처음 뜰 때의 읽기도 이것이 한다.
      .onChange(of: scenePhase, initial: true) { _, phase in
        switch phase {
        case .active:
          scheduler.appBecameActive()
          Task { await screens.refreshForToday() }
        case .background: scheduler.appEnteredBackground()
        default: break
        }
      }
      // 동기화가 서버에서 받아 오면 화면들이 저장소를 다시 읽는다. 화면마다 읽은 값을 들고 있어 이렇게 읽기 전에는 낡은 채로 남는다.
      .task { await scheduler.forEachFinishedRun { await screens.reloadAll() } }
      // 자정을 넘기면 오늘 탭을 새 날로 옮긴다. 알림은 임의 스레드에서 올 수 있어, `Notification`은 여기서 버리고 신호만 받는다.
      .task {
        for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged).map({ _ in () }) {
          await screens.refreshForToday()
        }
      }
  }

  /// 플랫폼별 루트. iOS는 하단 탭, 맥은 사이드바와 오른쪽 상세 칸. 앞으로 나옴 처리는 창 전체에 걸려 있어 여기 밖에 둔다.
  @ViewBuilder
  private var root: some View {
    #if os(macOS)
      MacRoot(screens: screens)
    #else
      PhoneRoot(screens: screens)
    #endif
  }
}

#Preview {
  // 메모리 저장소라 열기가 실패하지 않는다.
  let environment = try! AppEnvironment(mode: .test)
  return RootView(
    environment: environment, scheduler: SyncScheduler(connection: EnvironmentSyncConnection(environment)),
    addRequest: .constant(false))
}
