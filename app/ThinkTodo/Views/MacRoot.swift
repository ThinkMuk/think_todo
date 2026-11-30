#if os(macOS)
  import SwiftUI

  /// 맥 사이드바에서 고르는 섹션. 설정은 사이드바 맨 아래에 따로 놓는다.
  enum AppSection: Hashable {
    case today, calendar, categories, routines, settings
  }

  /// 맥의 루트: 왼쪽 사이드바, 가운데 내용, 오른쪽 상세 칸(오늘·달력만). 창은 하나다(앱이 `Window`로 연다).
  /// 읽기와 쓰기 신호는 `AppScreens`가 이어 주고, 로그인 시트·앞으로 나옴 처리는 `RootView`가 창 전체에 건다.
  struct MacRoot: View {
    let screens: AppScreens

    @State private var section: AppSection = .today
    /// 오른쪽 상세 칸에 열린 할 일. 오늘과 달력은 서로 다른 하루 뷰모델이라 id가 서로 통하지 않는다. 섹션을 바꾸면 지운다.
    @State private var selectedTodo: UUID?

    init(screens: AppScreens) {
      self.screens = screens
    }

    var body: some View {
      NavigationSplitView {
        sidebar
      } detail: {
        detail
      }
      // 창 최소 크기. 달력 320 + 고른 날 목록 280 + 상세 280 = 880, 남는 120이 사이드바 폭이다.
      // 사이드바와 상세 칸의 기본 폭(ideal)도 이 최솟값으로 두어, 처음 열린 최소 크기 창에서도 네 칸이 들어간다.
      // 설계의 "좁으면 상세부터 접힌다"는 이 최소 크기로 대신한다.
      .frame(minWidth: 1000, minHeight: 600)
    }

    private var sidebar: some View {
      List(selection: sidebarSelection) {
        Label("오늘", systemImage: "checklist").tag(AppSection.today)
        Label("달력", systemImage: "calendar").tag(AppSection.calendar)
        Label("카테고리", systemImage: "folder").tag(AppSection.categories)
        Label("루틴", systemImage: "repeat").tag(AppSection.routines)
      }
      .listStyle(.sidebar)
      .safeAreaInset(edge: .bottom, spacing: 0) { settingsButton }
      .navigationSplitViewColumnWidth(min: 120, ideal: 120, max: 220)
    }

    /// 목록 선택을 해제해도(옵셔널 `nil`) 섹션은 비지 않게, 새 값이 있을 때만 옮긴다.
    private var sidebarSelection: Binding<AppSection?> {
      Binding(get: { section }, set: { if let next = $0 { show(next) } })
    }

    /// 사이드바 맨 아래의 설정. 목록 밖에 고정해 두므로 고른 표시는 직접 그린다.
    private var settingsButton: some View {
      let isSelected = section == .settings
      return Button {
        show(.settings)
      } label: {
        Label("설정", systemImage: "gearshape")
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(DesignTokens.Spacing.small)
          .background(
            isSelected ? DesignTokens.ringTrack : Color.clear,
            in: RoundedRectangle(cornerRadius: DesignTokens.Spacing.small)
          )
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .padding(DesignTokens.Spacing.small)
      .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var detail: some View {
      switch section {
      case .today:
        TodayScreen(screens: screens, selection: $selectedTodo)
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
        DesignTokens.background
          .ignoresSafeArea()
          .onAppear { selection = nil }
      }
    }
  }
#endif
