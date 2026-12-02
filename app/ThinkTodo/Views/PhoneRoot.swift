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
    /// 딥링크·위젯의 "빠른 메모 열기" 요청(`RootView`가 건다). 켜지면 받자마자 끄고, 오늘 탭으로 옮겨 빠른 메모 시트를 연다.
    /// 시트가 못 떠도 요청이 켜진 채 남지 않아, 다음 딥링크가 다시 변화로 보인다.
    @Environment(\.addFocusRequest) private var addFocusRequest
    /// 딥링크·위젯의 "이 날 열기" 요청(`RootView`가 건다). 채워지면 받자마자 비우고, 달력 탭에서 그 날을 연다.
    @Environment(\.dayRequest) private var dayRequest
    /// 빠른 메모 시트를 올려 달라는 상태(화면에 실제로 떴는지와는 다르다).
    @State private var showsQuickMemo = false
    /// 딥링크가 오거나 오늘 화면의 `+`를 누를 때마다 올라가는 값. 시트가 이 값이 바뀌면 입력에 포커스를 받는다(이미 열려 있어도).
    @State private var memoFocusToken = 0
    /// 빠른 메모 시트가 화면에 실제로 떠 있는지(시트 내용이 나타나고 사라지는 때를 따른다).
    /// `showsQuickMemo`는 시트가 못 떠도 켜져 있을 수 있어, 알림을 미루는 근거로는 이 값을 쓴다.
    @State private var memoOnScreen = false
    /// 지금 열린(또는 열리는) 빠른 메모 시트의 닫힘 규칙. `+`는 이어 적기, 딥링크는 하나 적고 닫힘이다. 시트가 사라지면 비운다.
    @State private var memoCloseRule: QuickMemoCloseRule?

    init(screens: AppScreens) {
      self.screens = screens
    }

    var body: some View {
      TabView(selection: $tab) {
        NavigationStack(path: $todayPath) {
          TodayScreen(screens: screens, isAddPresented: isAddPresented)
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
      // 요청을 받자마자 끄고(시트가 못 떠도 켜진 채 남지 않게), 오늘 탭으로 가서(열려 있던 상세는 닫는다) 빠른 메모 시트를 연다.
      // 시트에는 매번 바뀌는 토큰을 넘겨 키보드를 올린다. 이미 열려 있으면 토큰만 바뀌어 시트가 다시 포커스를 받는다.
      // 딥링크로 열면 하나 적고 닫히지만, `+`로 열어 둔 채 딥링크가 오면 이어 적기가 유지된다(규칙이 바뀌지 않는다).
      .onChange(of: addFocusRequest.wrappedValue, initial: true) { _, _ in
        guard AddRequest.consume(addFocusRequest) else { return }
        tab = .today
        todayPath = []
        memoFocusToken += 1
        memoCloseRule = rule(opener: .deepLink)
        showsQuickMemo = true
      }
      // 날 열기 요청도 받자마자 비운다. 달력 탭으로 가서(열려 있던 상세는 닫는다) 그 날을 고르고 그 달을 보인다.
      // `initial: true`라 앱이 꺼져 있다가 위젯으로 열려 요청이 이미 채워진 채 뜬 경우도 받는다.
      // 빠른 메모 시트가 떠 있으면 시트는 그대로 둔다(적던 글을 지킨다). 시트를 닫으면 그 날이 보인다.
      .onChange(of: dayRequest.wrappedValue, initial: true) { _, _ in
        guard let date = DayRequest.consume(dayRequest) else { return }
        tab = .calendar
        calendarPath = []
        Task { await screens.open(date) }
      }
      // 시트가 떠 있는 동안 오늘 목록의 오류 알림을 미룬다(시트가 저장 실패를 직접 알린다).
      .environment(\.defersErrorAlert, memoOnScreen)
      .sheet(isPresented: $showsQuickMemo) {
        QuickMemoSheet(model: screens.today, focusToken: memoFocusToken, closeRule: memoCloseRule ?? .closesAfterAdd)
          .onAppear { memoOnScreen = true }
          .onDisappear {
            memoOnScreen = false
            memoCloseRule = nil
          }
      }
    }

    /// 오늘 화면의 `+`가 쓰는 바인딩. 켜면 토큰을 올리고(이미 열려 있어도 입력이 다시 포커스를 받게) 이어 적기 규칙으로 빠른 메모 시트를 연다.
    private var isAddPresented: Binding<Bool> {
      Binding(
        get: { showsQuickMemo },
        set: { requested in
          if requested {
            memoFocusToken += 1
            memoCloseRule = rule(opener: .addButton)
          }
          showsQuickMemo = requested
        })
    }

    /// 이 여는 곳의 닫힘 규칙. 시트가 이미 떠 있으면 그 규칙을 그대로 둔다(`QuickMemoPresentation`).
    private func rule(opener: QuickMemoOpener) -> QuickMemoCloseRule {
      QuickMemoPresentation.rule(
        opener: opener, current: memoOnScreen ? memoCloseRule : nil, alwaysStaysOpen: false)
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
