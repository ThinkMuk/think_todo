#if os(macOS)
  import AppKit
  import SwiftUI
  import ThinkTodoCore

  /// 미루기 날짜 고르기(맥, 설계 6.2~6.4). "미루기" 단추에 붙는 팝오버의 내용이다: 폭 320, 높이는 내용만큼.
  /// 위에서 아래로 머리(제목, 원래 날짜, ×), 빠른 선택 셋, 달력(사이드바 달력과 같은 칸), 아랫줄(고른 날, 취소, 옮기기).
  /// 빠른 선택·날짜 칸 한 번 누르기·키보드 이동은 고른 날만 바꾼다. "옮기기", Return, 날짜 칸 두 번 누르기만 옮긴다(`onMove`).
  /// 상태와 규칙은 `PostponePickerState`가 맡고, 이 뷰는 그리기와 키·초점 연결만 한다.
  /// 달 데이터는 이 화면만의 `MonthViewModel`로 읽는다(`AppScreens.makePostponeMonth`). 사이드바의 달을 같이 쓰면 여기서 넘길 때 사이드바도 넘어간다.
  struct PostponeDatePicker: View {
    /// 옮길 날을 알린다. 한 번만 부른다(`PostponePickerState.requestMove`). 팝오버를 닫는 일은 부르는 쪽이 한다.
    let onMove: (CalendarDate) -> Void
    /// 옮기지 않고 닫는다("취소", ×, Esc).
    let onClose: () -> Void
    private let month: MonthViewModel

    @State private var state: PostponePickerState
    /// 날짜 칸 묶음의 키보드 초점. 열리면 켠다(화살표가 바로 먹는다). 칸마다 따로 서지 않는다.
    @FocusState private var gridFocused: Bool

    /// 팝오버 폭.
    static let width: CGFloat = 320
    /// 날짜 칸 높이.
    static let cellHeight: CGFloat = 38
    /// 빠른 선택 단추의 모서리(설계 6.2: 12).
    private static let shortcutRadius: CGFloat = 12

    /// `todoDate`는 그 할 일이 지금 있는 날, `today`는 오늘. `month`는 처음 고를 날이 속한 달을 보여 주는 모델이다
    /// (`PostponePickerState(todoDate:today:).selected`가 속한 달. 읽기는 이 뷰가 한다).
    init(
      todoDate: CalendarDate, today: CalendarDate, month: MonthViewModel,
      onMove: @escaping (CalendarDate) -> Void, onClose: @escaping () -> Void
    ) {
      self.month = month
      self.onMove = onMove
      self.onClose = onClose
      _state = State(initialValue: PostponePickerState(todoDate: todoDate, today: today))
    }

    var body: some View {
      VStack(alignment: .leading, spacing: DesignTokens.Space.sm) {
        header
        shortcutRow
        monthGrid
        footer
      }
      .padding(DesignTokens.Space.md)
      .frame(width: Self.width)
      .background(DesignTokens.Palette.surface)
      .task { await month.load() }
      .task {
        // 팝오버가 올라와 키 창이 된 뒤에 초점을 준다. 기다리는 사이 닫혔으면(취소) 주지 않는다.
        try? await Task.sleep(for: MacEditFocus.delay)
        guard !Task.isCancelled else { return }
        gridFocused = true
      }
    }

    /// 고른 날이 보이는 달 밖이면 그 달로 넘겨 읽는다. 빠른 선택과 키보드 이동이 부른다.
    /// 고른 날이 그대로여도(달을 넘겨 본 뒤 이미 골라진 날의 빠른 선택을 누르거나 Home) 달은 돌아와야 해서 값 바뀜을 보지 않고 직접 부른다.
    /// 달을 직접 넘길 때(‹ ›)는 부르지 않아 고른 날을 두고 달만 움직인다.
    private func showSelectedMonth() {
      guard !state.isSelectedVisible(year: month.year, month: month.month) else { return }
      month.show(state.selected)
      Task { await month.load() }
    }

    // MARK: 머리

    /// 왼쪽에 "미루기"와 원래 날짜 한 줄, 오른쪽에 ×. 모달의 머리와 같은 배치다.
    private var header: some View {
      HStack(spacing: DesignTokens.Space.xs) {
        VStack(alignment: .leading, spacing: 0) {
          Text(AppAction.postponePick.title)
            .font(DesignTokens.Typography.heading)
            .foregroundStyle(DesignTokens.Palette.textPrimary)
          Text(state.originText)
            .font(DesignTokens.Typography.caption)
            .foregroundStyle(DesignTokens.Palette.textMuted)
        }
        Spacer(minLength: DesignTokens.Space.md)
        IconButton(.close) { onClose() }
          // 클릭 영역이 글리프 밖으로 번진 만큼 오른쪽으로 내어, 아이콘 글리프가 오른쪽 16에 앉게 한다.
          .padding(.trailing, -DesignTokens.Density.current.iconTrailingBleed)
      }
    }

    // MARK: 빠른 선택

    /// 단추 셋이 한 줄. 폭은 글자 길이에 맞추고 남는 폭을 똑같이 나눠 채운다.
    private var shortcutRow: some View {
      FillRow(spacing: DesignTokens.Space.xs) {
        ForEach(state.shortcuts, id: \.date) { shortcut in
          shortcutButton(shortcut)
        }
      }
    }

    /// 윗줄 이름, 아랫줄 날짜. 누르면 그 날을 고르기만 한다(옮기지 않는다).
    private func shortcutButton(_ shortcut: PostponePlan.Shortcut) -> some View {
      Button {
        state.choose(shortcut)
        showSelectedMonth()
        gridFocused = true
      } label: {
        VStack(spacing: 0) {
          Text(shortcut.title)
            .font(DesignTokens.Typography.label)
            .foregroundStyle(DesignTokens.Palette.textPrimary)
          Text(shortcut.caption)
            .font(DesignTokens.Typography.micro)
            .foregroundStyle(DesignTokens.Palette.textMuted)
        }
        .lineLimit(1)
        .padding(.horizontal, DesignTokens.Space.sm)
        .frame(maxWidth: .infinity)
        .frame(height: DesignTokens.Size.rowMin)
        .contentShape(Rectangle())
        // `raised` 면 위라 호버 면은 한 단계 밝은 `line`이다(`raised`를 쓰면 보이지 않는다).
        .hoverHighlight(radius: Self.shortcutRadius, color: DesignTokens.Palette.line)
        .background(DesignTokens.Palette.raised, in: RoundedRectangle(cornerRadius: Self.shortcutRadius))
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(shortcut.title), \(shortcut.caption)")
    }

    // MARK: 달력

    /// 사이드바 달력과 같은 `MonthView`에 날짜만 있는 칸을 쓴다. 오늘 앞과 원래 날짜는 고를 수 없다.
    private var monthGrid: some View {
      MonthView(
        model: month, selected: state.selected, today: state.rules.today, cellHeight: Self.cellHeight,
        variant: .dateOnly, isEnabled: state.isSelectable, origin: state.origin,
        earliestMonth: state.rules.earliestMonth,
        keyboard: MonthGridKeyboard(
          isFocused: $gridFocused, ringDate: gridFocused ? state.selected : nil, onKeyPress: handleKey)
      ) { date in
        tap(date)
      }
    }

    /// 날짜 칸을 눌렀다. 한 번은 고르기만, 같은 날을 두 번 연달아 누르면 옮긴다.
    /// 칸 단추는 키보드 초점에서 빠져 있어서 눌러도 초점이 안 오므로 묶음에 직접 준다.
    private func tap(_ date: CalendarDate) {
      gridFocused = true
      switch state.tap(date, at: Date(), doubleClickInterval: NSEvent.doubleClickInterval) {
      case .move: requestMove()
      case .selected, .ignored: break
      }
    }

    /// 날짜 칸 묶음이 초점일 때의 키. ← → 하루, ↑ ↓ 한 주, Page Up/Down 한 달, Home 오늘, Return 옮기기.
    /// 화살표 키에는 시스템이 붙인 `.function`·`.numericPad` 표시가 있어서 사람이 누른 ⌘ ⌃ ⌥ ⇧만 본다(함께 눌렸으면 다른 단축키에 양보한다).
    private func handleKey(_ press: KeyPress) -> KeyPress.Result {
      guard press.modifiers.isDisjoint(with: [.command, .control, .option, .shift]) else { return .ignored }
      switch press.key {
      case .leftArrow: state.move(.day(-1))
      case .rightArrow: state.move(.day(1))
      case .upArrow: state.move(.week(-1))
      case .downArrow: state.move(.week(1))
      case .pageUp: state.move(.month(-1))
      case .pageDown: state.move(.month(1))
      case .home: state.move(.today)
      case .return:
        requestMove()
        return .handled
      default: return .ignored
      }
      showSelectedMonth()
      return .handled
    }

    // MARK: 아랫줄

    /// 왼쪽에 고른 날 "12월 9일 수요일로", 오른쪽에 "취소"(Esc)와 "옮기기"(Return).
    private var footer: some View {
      HStack(spacing: DesignTokens.Space.xs) {
        Text(state.selectedText)
          .font(DesignTokens.Typography.label)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
        Spacer(minLength: DesignTokens.Space.xs)
        Button("취소") { onClose() }
          .buttonStyle(.app(.secondary, size: .compact))
          .keyboardShortcut(.cancelAction)
        Button("옮기기") { requestMove() }
          .buttonStyle(.app(.primary, size: .compact))
          .keyboardShortcut(.defaultAction)
      }
    }

    /// 고른 날로 옮긴다. Return과 "옮기기"가 겹쳐도 한 번만 알린다.
    private func requestMove() {
      guard let target = state.requestMove() else { return }
      onMove(target)
    }
  }

  /// 자식들을 한 줄에 놓는다: 폭은 각자 글자 길이만큼이고, 남는 폭을 똑같이 나눠 더한다(모자라면 같은 비율로 줄인다).
  private struct FillRow: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
      let natural = sizes.reduce(0) { $0 + $1.width } + gaps(subviews.count)
      return CGSize(width: proposal.width ?? natural, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
      let naturals = subviews.map { $0.sizeThatFits(.unspecified).width }
      let available = max(bounds.width - gaps(subviews.count), 0)
      let total = naturals.reduce(0, +)
      // 남으면 똑같이 나눠 더하고, 모자라면 같은 비율로 줄인다.
      let extra = subviews.isEmpty ? 0 : max(available - total, 0) / CGFloat(subviews.count)
      let scale = total > available && total > 0 ? available / total : 1
      var x = bounds.minX
      for (subview, natural) in zip(subviews, naturals) {
        let width = natural * scale + extra
        subview.place(
          at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
          proposal: ProposedViewSize(width: width, height: bounds.height))
        x += width + spacing
      }
    }

    private func gaps(_ count: Int) -> CGFloat {
      spacing * CGFloat(max(count - 1, 0))
    }
  }
#endif
