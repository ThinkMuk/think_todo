#if os(iOS)
  import SwiftUI

  /// 하단 탭 4개(오늘, 달력, 관리, 설정)가 루트인 화면. 탭마다 자기 `NavigationStack`을 가진다.
  /// 읽기와 쓰기 신호는 `AppScreens`가 이어 주므로 이 뷰는 화면을 놓기만 한다.
  struct PhoneRoot: View {
    let screens: AppScreens

    private enum Tab: Hashable {
      case today, calendar, manage, settings
    }

    @State private var tab: Tab = .today
    /// 오늘·달력 스택에 열려 있는 할 일 상세(`UUID`).
    @State private var todayPath: [UUID] = []
    @State private var calendarPath: [UUID] = []
    /// 딥링크의 "추가 입력에 포커스" 요청(`RootView`가 건다). 켜지면 오늘 탭으로 옮기고 빠른 메모 시트를 연다. 끄는 일은 시트가 한다.
    @Environment(\.addFocusRequest) private var addFocusRequest
    /// 빠른 메모 시트가 열려 있는지.
    @State private var showsQuickMemo = false

    init(screens: AppScreens) {
      self.screens = screens
    }

    var body: some View {
      TabView(selection: $tab) {
        NavigationStack(path: $todayPath) {
          TodayScreen(screens: screens)
            .navigationDestination(for: UUID.self) { id in
              TodoDetailHost(model: screens.today, id: id) { close(id, in: $todayPath) }
            }
        }
        .canvasBars()
        .tabItem { Label("오늘", systemImage: "checklist") }
        .tag(Tab.today)

        NavigationStack(path: $calendarPath) {
          CalendarScreen(screens: screens)
            .navigationDestination(for: UUID.self) { id in
              TodoDetailHost(model: screens.picked, id: id) { close(id, in: $calendarPath) }
            }
        }
        .canvasBars()
        .tabItem { Label("달력", systemImage: "calendar") }
        .tag(Tab.calendar)

        NavigationStack { ManageScreen(manage: screens.manage) }
          .canvasBars()
          .tabItem { Label("관리", systemImage: "folder") }
          .tag(Tab.manage)

        NavigationStack { SettingsView(model: screens.settings) }
          .canvasBars()
          .tabItem { Label("설정", systemImage: "gearshape") }
          .tag(Tab.settings)
      }
      // 오늘 탭으로 가고(열려 있던 상세는 닫는다), 빠른 메모 시트를 연다. 요청은 켜 둔 채 두어 시트가 받아 키보드를 올린다.
      // 이미 열려 있으면 시트가 이 요청으로 다시 포커스를 받는다.
      .onChange(of: addFocusRequest.wrappedValue, initial: true) { _, requested in
        guard requested else { return }
        tab = .today
        todayPath = []
        showsQuickMemo = true
      }
      .sheet(isPresented: $showsQuickMemo) {
        QuickMemoSheet(model: screens.today)
      }
    }

    /// 그 할 일의 상세를 스택에서 뺀다. 이미 빠졌으면 아무것도 하지 않는다
    /// (미루기 성공과 "할 일이 사라짐"이 거의 동시에 닫기를 불러도 한 번만 빠진다).
    private func close(_ id: UUID, in path: Binding<[UUID]>) {
      guard let index = path.wrappedValue.lastIndex(of: id) else { return }
      path.wrappedValue.remove(at: index)
    }
  }

  extension View {
    /// 내비게이션 막대와 탭 막대를 늘 canvas 색으로 채운다. 스크롤하면 시스템이 막대를 반투명 회색으로 바꾸는 것을 막는다.
    fileprivate func canvasBars() -> some View {
      toolbarBackground(DesignTokens.Palette.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarBackground(DesignTokens.Palette.canvas, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }
  }

  /// 상세 한 장. 열려 있는 동안 그 할 일이 사라지면(다른 기기의 삭제, 다른 화면에서 미룸) 빈 화면에 남지 않게 스스로 닫는다.
  private struct TodoDetailHost: View {
    let model: DayViewModel
    let id: UUID
    let onClose: () -> Void

    var body: some View {
      if let todo = model.todo(id: id) {
        TodoDetailView(model: model, todo: todo, onClose: onClose)
      } else {
        DesignTokens.Palette.canvas
          .ignoresSafeArea()
          .onAppear(perform: onClose)
      }
    }
  }
#endif
