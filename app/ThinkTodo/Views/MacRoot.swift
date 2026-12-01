#if os(macOS)
  import SwiftUI

  /// 맥 사이드바에서 고르는 섹션. 설정은 사이드바 맨 아래에 따로 놓는다.
  enum AppSection: Hashable {
    case today, calendar, categories, routines, settings
  }

  /// 맥의 루트: 왼쪽 사이드바, 가운데 내용, 오른쪽 상세 칸(오늘·달력만). 창은 하나다(앱이 `Window`로 연다).
  /// 읽기와 쓰기 신호는 `AppScreens`가 이어 주고, 앞으로 나옴 처리는 `RootView`가 창 전체에 건다.
  struct MacRoot: View {
    let screens: AppScreens

    @State private var section: AppSection = .today
    /// 오른쪽 상세 칸에 열린 할 일. 오늘과 달력은 서로 다른 하루 뷰모델이라 id가 서로 통하지 않는다. 섹션을 바꾸면 지운다.
    @State private var selectedTodo: UUID?
    /// "빠른 메모 열기" 요청(`RootView`가 건다. 딥링크와 앱 메뉴의 ⌘N이 켠다). 켜지면 받자마자 끄고(`AddRequest`), 오늘 섹션으로 옮겨 빠른 메모를 연다.
    @Environment(\.addFocusRequest) private var addFocusRequest
    /// 빠른 메모 시트를 올려 달라는 상태. 오늘 화면의 `+`와 위 요청이 켠다.
    @State private var showsQuickMemo = false
    /// 열어 달라는 요청이 올 때마다 올라가는 값. 빠른 메모가 이 값이 바뀌면 입력에 포커스를 받는다(이미 열려 있어도).
    @State private var memoFocusToken = 0
    /// 빠른 메모 시트가 화면에 실제로 떠 있는지(시트 내용이 나타나고 사라지는 때를 따른다). 알림을 미루는 근거다.
    @State private var memoOnScreen = false

    init(screens: AppScreens) {
      self.screens = screens
    }

    var body: some View {
      NavigationSplitView {
        sidebar
      } detail: {
        detail
      }
      // 창 최소 크기. 사이드바와 상세 칸(280)을 뺀 나머지를 달력과 고른 날 목록이 반씩 나눈다(두 칸에는 최소 너비가 없다).
      // 사이드바와 상세 칸의 기본 폭(ideal)도 최솟값으로 두어, 처음 열린 최소 크기 창에서도 네 칸이 들어간다.
      // 설계의 "좁으면 상세부터 접힌다"는 이 최소 크기로 대신한다.
      .frame(minWidth: 1000, minHeight: 600)
      .onChange(of: addFocusRequest.wrappedValue, initial: true) { _, _ in
        if AddRequest.consume(addFocusRequest) {
          show(.today)
          memoFocusToken += 1
          showsQuickMemo = true
        }
      }
      // 시트가 떠 있는 동안 오늘 목록의 오류 알림을 미룬다(시트가 저장 실패를 직접 알린다).
      .environment(\.defersErrorAlert, memoOnScreen)
      // 맥의 빠른 메모는 팝오버가 아니라 시트다. 팝오버는 바깥 클릭으로 닫히고, 적던 글을 지키는 `interactiveDismissDisabled`가 통하는지 보장이 없다.
      // 시트는 닫는 길이 오른쪽 위 닫기 아이콘과 esc뿐이고, 둘 다 적던 글을 저장한 뒤 닫는다(`QuickMemoForm`).
      .sheet(isPresented: $showsQuickMemo) {
        QuickMemoForm(
          model: screens.today, focusToken: memoFocusToken,
          closeRule: QuickMemoPresentation.rule(opener: .addButton, current: nil, alwaysStaysOpen: true),
          onClose: { showsQuickMemo = false }
        )
        // 폭은 카테고리 편집 시트(`CategoryEditView`)의 최소 폭과 같은 값이다.
        .frame(width: 400)
        .presentationBackground(DesignTokens.Palette.surface)
        .onAppear { memoOnScreen = true }
        .onDisappear { memoOnScreen = false }
      }
    }

    /// 오늘 화면의 `+`가 쓰는 바인딩. 켜면 토큰을 올려(이미 열려 있어도 입력이 다시 포커스를 받게) 빠른 메모 시트를 연다.
    private var isAddPresented: Binding<Bool> {
      Binding(
        get: { showsQuickMemo },
        set: { requested in
          if requested { memoFocusToken += 1 }
          showsQuickMemo = requested
        })
    }

    private var sidebar: some View {
      List(selection: sidebarSelection) {
        sidebarRow("오늘", systemImage: "checklist", section: .today)
        sidebarRow("달력", systemImage: "calendar", section: .calendar)
        sidebarRow("카테고리", systemImage: "folder", section: .categories)
        sidebarRow("루틴", systemImage: "repeat", section: .routines)
      }
      .listStyle(.sidebar)
      .safeAreaInset(edge: .bottom, spacing: 0) { settingsButton }
      .navigationSplitViewColumnWidth(min: 120, ideal: 120, max: 220)
    }

    /// 목록 선택을 해제해도(옵셔널 `nil`) 섹션은 비지 않게, 새 값이 있을 때만 옮긴다.
    private var sidebarSelection: Binding<AppSection?> {
      Binding(get: { section }, set: { if let next = $0 { show(next) } })
    }

    /// 사이드바 한 줄. 고른 표시(면·아이콘·글자)는 `SidebarRowLabel`이 그리고, 목록 쪽 행 바탕은 비워 둔다.
    /// 사이드바 폭이 120이라 시스템이 주는 행 좌우 여백은 줄여, "카테고리"가 잘리지 않게 한다.
    private func sidebarRow(_ title: String, systemImage: String, section tag: AppSection) -> some View {
      SidebarRowLabel(title, systemImage: systemImage, isSelected: section == tag)
        .tag(tag)
        .listRowInsets(EdgeInsets(top: 0, leading: DesignTokens.Space.xxs, bottom: 0, trailing: DesignTokens.Space.xxs))
        .listRowBackground(Color.clear)
    }

    /// 사이드바 맨 아래의 설정. 목록 밖에 고정해 두므로 누르는 동작은 직접 받고, 모양은 다른 줄과 같은 `SidebarRowLabel`이다.
    private var settingsButton: some View {
      Button {
        show(.settings)
      } label: {
        SidebarRowLabel("설정", systemImage: "gearshape", isSelected: section == .settings)
      }
      .buttonStyle(.plain)
      .padding(.horizontal, DesignTokens.Space.xs)
      .padding(.vertical, DesignTokens.Space.xxs)
    }

    @ViewBuilder
    private var detail: some View {
      switch section {
      case .today:
        TodayScreen(screens: screens, selection: $selectedTodo, isAddPresented: isAddPresented)
          .todoInspector(model: screens.today, selection: $selectedTodo)
      case .calendar:
        CalendarScreen(screens: screens, selection: $selectedTodo)
          .todoInspector(model: screens.picked, selection: $selectedTodo)
      case .categories:
        NavigationStack { CategoryListView(model: screens.manage) }
      case .routines:
        NavigationStack { RoutineListView(model: screens.manage) }
      case .settings:
        NavigationStack { SettingsView(model: screens.settings) }
      }
    }

    /// 섹션을 옮긴다. 선택은 같은 갱신에서 함께 지워, 앞 섹션의 id가 새 칸에 한 프레임도 넘어가지 않게 한다.
    private func show(_ next: AppSection) {
      guard next != section else { return }
      selectedTodo = nil
      section = next
    }
  }

  extension View {
    /// 오른쪽 상세 칸. 고른 할 일이 있을 때만 열리고, 칸을 접으면 선택도 지운다.
    fileprivate func todoInspector(model: DayViewModel, selection: Binding<UUID?>) -> some View {
      inspector(
        isPresented: Binding(
          get: { selection.wrappedValue != nil }, set: { if !$0 { selection.wrappedValue = nil } })
      ) {
        TodoInspectorContent(model: model, selection: selection)
          .inspectorColumnWidth(min: 280, ideal: 280, max: 420)
      }
    }
  }

  /// 상세 칸의 내용. 고른 할 일이 사라지면(삭제, 미루기, 동기화) 선택을 지워 칸을 닫는다.
  private struct TodoInspectorContent: View {
    let model: DayViewModel
    @Binding var selection: UUID?

    var body: some View {
      if let id = selection, let todo = model.todo(id: id) {
        // `.id`가 없으면 다른 할 일로 바꿔 끼울 때 앞 뷰의 입력값이 남고 저장도 돌지 않는다.
        // 있으면 앞 뷰가 사라지며 저장하고, 새 뷰는 새 값으로 시작한다.
        TodoDetailView(model: model, todo: todo) { selection = nil }
          .id(todo.id)
      } else {
        DesignTokens.Palette.canvas
          .ignoresSafeArea()
          .onAppear { selection = nil }
      }
    }
  }
#endif
