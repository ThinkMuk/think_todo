#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 창 본문이 보여 주는 것. 보드가 기본이고, 나머지는 위 막대의 아이콘이 여는 관리 화면이다.
  enum MacPane: Hashable {
    case board, categories, routines, settings
  }

  /// 맥의 루트: 위 막대, 왼쪽 사이드바, 오른쪽의 주간 보드 패널. 창은 하나다(앱이 `Window`로 연다).
  /// 읽기와 쓰기 신호는 `AppScreens`가 이어 주고, 앞으로 나옴 처리는 `RootView`가 창 전체에 건다.
  ///
  /// 고른 할 일(`selection`)은 창 전체에서 하나다. 고른 날이 바뀌거나, 그 할 일이 사라지거나(삭제, 미루기, 동기화),
  /// 관리 화면으로 가면 지운다. 카테고리 거르기(`filter`)는 사이드바가 걸고 보드의 모든 칸이 따른다.
  struct MacRoot: View {
    let screens: AppScreens

    /// 오른쪽 상세 자리에 열린 할 일. 어느 모델이 들고 있는지까지 담아 상세가 그 모델로 저장한다.
    @State private var selection: MacSelection?
    @State private var filter = CategoryFilter.all
    @State private var pane = MacPane.board
    /// 올라갈 때마다 고른 날 칸의 입력 줄이 포커스를 받는다(옆 날 칸의 `+`가 올린다).
    @State private var inputFocusToken = 0
    /// "빠른 메모 열기" 요청(`RootView`가 건다. 딥링크와 앱 메뉴의 ⌘N이 켠다). 켜지면 받자마자 끄고(`AddRequest`), 보드로 돌아와 빠른 메모를 연다.
    @Environment(\.addFocusRequest) private var addFocusRequest
    /// 앱이 다시 앞으로 올 때(`.active`) 오늘 목록의 제자리 행을 정리하는 데 쓴다(다시 읽기는 `RootView`가 같은 신호로 한다).
    @Environment(\.scenePhase) private var scenePhase
    /// 빠른 메모 시트를 올려 달라는 상태. 위 막대의 "새 할 일"과 위 요청이 켠다.
    @State private var showsQuickMemo = false
    /// 열어 달라는 요청이 올 때마다 올라가는 값. 빠른 메모가 이 값이 바뀌면 입력에 포커스를 받는다(이미 열려 있어도).
    @State private var memoFocusToken = 0
    /// 빠른 메모 시트가 화면에 실제로 떠 있는지(시트 내용이 나타나고 사라지는 때를 따른다). 알림을 미루는 근거다.
    @State private var memoOnScreen = false

    /// `initialSelection`은 렌더 테스트가 할 일이 열린 모습을 그릴 때만 쓴다.
    init(screens: AppScreens, initialSelection: MacSelection? = nil) {
      self.screens = screens
      _selection = State(initialValue: initialSelection)
    }

    var body: some View {
      VStack(spacing: 0) {
        MacTopBar(pane: pane, onShow: show, onNewTodo: openQuickMemo)
        content
      }
      .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
      .background(shortcuts)
      .boardKeys(isBoard: pane == .board, sheetShown: showsQuickMemo, onAction: move)
      // 창 최소 크기. 이 폭에서도 고른 날 칸이 최소 폭을 지키도록 `MacLayout`이 칸을 줄인다.
      .frame(minWidth: MacLayout.minWindowWidth, minHeight: MacLayout.minWindowHeight)
      .onChange(of: addFocusRequest.wrappedValue, initial: true) { _, _ in
        if AddRequest.consume(addFocusRequest) {
          showBoard()
          openQuickMemo()
        }
      }
      // 고른 날이 바뀌면 앞 날의 선택을 닫고, 방금 체크해 제자리에 둔 밀린 일 행도 정리한다.
      .onChange(of: screens.picked.date) { _, _ in
        selection = nil
        screens.today.settle()
      }
      // 앱이 다시 앞으로 오면 방금 체크해 제자리에 둔 밀린 일 행도 정리한다(설계 6.6).
      .onChange(of: scenePhase) { _, phase in
        if phase == .active { screens.today.settle() }
      }
      // 고른 할 일이 사라지면 상세 칸을 닫는다.
      .onChange(of: selectionIsStale) { _, isStale in
        if isStale { selection = nil }
      }
      // 거르던 카테고리가 지워지면 전체로 돌린다.
      .onChange(of: filterIsStale) { _, isStale in
        if isStale { filter = .all }
      }
      // 시트가 떠 있는 동안 오류 알림을 미룬다(시트가 저장 실패를 직접 알린다).
      .environment(\.defersErrorAlert, memoOnScreen)
      .alert(
        "문제가 생겼어요",
        isPresented: Binding(
          get: { errorMessage != nil && !memoOnScreen }, set: { if !$0 { dismissErrors() } })
      ) {
        Button("확인", role: .cancel) {}
      } message: {
        Text(errorMessage ?? "")
      }
      // 맥의 빠른 메모는 팝오버가 아니라 시트다. 팝오버는 바깥 클릭으로 닫히고, 적던 글을 지키는 `interactiveDismissDisabled`가 통하는지 보장이 없다.
      // 시트는 닫는 길이 오른쪽 위 닫기 아이콘과 esc뿐이고, 둘 다 적던 글을 저장한 뒤 닫는다(`QuickMemoForm`).
      // 빠른 메모는 늘 오늘에 추가한다. 고른 날은 그대로 둔다.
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

    // MARK: 본문

    @ViewBuilder
    private var content: some View {
      switch pane {
      case .board: board
      case .categories: managementPane { CategoryListView(model: screens.manage) }
      case .routines: managementPane { RoutineListView(model: screens.manage) }
      case .settings: managementPane { SettingsView(model: screens.settings) }
      }
    }

    /// 사이드바(280)와 패널. 칸 구성은 창 폭과 고른 할 일이 있는지로 정한다.
    private var board: some View {
      GeometryReader { proxy in
        let layout = MacLayout.make(width: proxy.size.width, hasSelection: selection != nil)
        HStack(alignment: .top, spacing: 0) {
          MacSidebar(screens: screens, filter: $filter, onPick: pick)
            .frame(width: MacLayout.sidebarWidth)
          MacBoardPanel(
            screens: screens, layout: layout, filter: filter, selection: $selection, focusToken: inputFocusToken,
            onPick: pick, onAddTo: addTo
          )
          .padding(.trailing, DesignTokens.Space.md)
          .padding(.bottom, DesignTokens.Space.md)
        }
      }
    }

    /// 관리 화면. 위에 보드로 돌아가는 줄이 있고, 아래는 예전 그대로의 화면이다.
    private func managementPane<Pane: View>(@ViewBuilder _ pane: () -> Pane) -> some View {
      VStack(alignment: .leading, spacing: 0) {
        Button {
          showBoard()
        } label: {
          Label("보드로", systemImage: "chevron.left")
        }
        .buttonStyle(.app(.plain, size: .compact))
        .padding(.horizontal, DesignTokens.Space.md)
        NavigationStack { pane() }
          .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sheet))
          .padding(.horizontal, DesignTokens.Space.md)
          .padding(.bottom, DesignTokens.Space.md)
      }
    }

    // MARK: 동작

    private func pick(_ date: CalendarDate) {
      Task { await screens.pick(date) }
    }

    /// 옆 날 칸의 `+`: 그날을 고르고 입력 줄에 포커스를 준다.
    private func addTo(_ date: CalendarDate) {
      pick(date)
      inputFocusToken += 1
    }

    /// 열 때마다 토큰을 올려(이미 열려 있어도 입력이 다시 포커스를 받게) 빠른 메모 시트를 연다.
    private func openQuickMemo() {
      memoFocusToken += 1
      showsQuickMemo = true
    }

    /// 관리 아이콘: 다른 화면이면 그리로, 이미 열린 화면이면 보드로 돌아온다. 관리 화면에는 상세 칸이 없어 선택은 지운다.
    private func show(_ next: MacPane) {
      if pane == next {
        showBoard()
      } else {
        selection = nil
        pane = next
      }
    }

    /// 보드로 돌아온다. 보드를 떠나 있는 동안 바뀐 오늘 목록의 제자리 행을 정리한다.
    private func showBoard() {
      guard pane != .board else { return }
      screens.today.settle()
      pane = .board
    }

    // MARK: 정합성

    /// 고른 할 일을 지금 모델에서 더 읽을 수 없는지.
    private var selectionIsStale: Bool {
      guard let selection else { return false }
      return screens.todo(for: selection) == nil
    }

    /// 거르는 카테고리가 이 주의 카테고리 목록에서 사라졌는지.
    private var filterIsStale: Bool {
      guard case .category(let id) = filter else { return false }
      return !screens.week.categories.contains { $0.id == id }
    }

    // MARK: 오류 알림

    /// 보드가 읽는 모든 모델의 오류 중 먼저 걸린 하나. 닫으면 전부 지운다(한 알림으로 모은다).
    private var errorMessage: String? {
      [screens.picked, screens.before, screens.after, screens.today].compactMap(\.errorMessage).first
        ?? screens.week.errorMessage ?? screens.month.errorMessage
    }

    private func dismissErrors() {
      for model in [screens.picked, screens.before, screens.after, screens.today] { model.dismissError() }
      screens.week.dismissError()
      screens.month.dismissError()
    }

    // MARK: 단축키

    /// 고른 날을 `BoardShortcut`이 정한 만큼 옮긴다(⌘← → 하루, ⌥⌘← → 한 주). 키는 `boardKeys`가 받는다.
    /// 글 칸에 포커스가 있거나 관리 화면이면 키가 여기까지 오지 않는다.
    /// `boardKeys`가 나타날 때의 클로저를 계속 쓰므로 `screens`(참조)만 건드린다.
    private func move(_ shortcut: BoardShortcut) {
      pick(screens.picked.date.adding(days: shortcut.dayOffset))
    }

    /// 보이지 않는 단축키 버튼들. ⌘T 오늘, esc는 상세가 열려 있을 때만 닫는다.
    private var shortcuts: some View {
      Group {
        Button("오늘로") { pick(screens.todayDate) }
          .keyboardShortcut("t", modifiers: .command)
        if selection != nil {
          Button("상세 닫기") { selection = nil }
            .keyboardShortcut(.cancelAction)
        }
      }
      .opacity(0)
      .frame(width: 0, height: 0)
      .accessibilityHidden(true)
    }
  }
#endif
