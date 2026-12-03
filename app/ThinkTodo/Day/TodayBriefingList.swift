import SwiftUI
import ThinkTodoCore

/// 오늘 탭의 브리핑 목록: 맨 위 한 문장, 밀린 일 / 오늘 남은 일(+ 루틴 후보) / 끝낸 일(접힘) 세 섹션, 맨 아래 요약 자리.
/// 그릴 행이 없는 섹션은 머리글도 그리지 않는다. 세 섹션이 모두 비면 문장 카드만 남는다.
///
/// 섹션을 그릴지는 행이 있는지로, 머리글의 숫자는 지금 저장된 개수로 정한다. 방금 체크한 행은 제자리에 남으므로
/// 체크 직후에는 둘이 어긋난다(예: 마지막 남은 일을 체크하면 "오늘 남은 일 0" 아래에 그 행이 그대로 있다).
/// 자리 정리(`DayViewModel.settle`)는 이 화면이 사라질 때와 앱이 다시 앞으로 올 때 한다.
///
/// 행을 누르면 `DayListView`와 같다: 선택 바인딩이 없으면 `NavigationLink(value: todo.id)`(쓰는 쪽이
/// `navigationDestination(for: UUID.self)`를 건다), 있으면 `selection`에 id가 들어간다(맥의 오른쪽 상세 칸).
/// 순서 편집과 입력 줄은 없다(할 일 추가는 `+`가 여는 빠른 메모가 한다).
struct TodayBriefingList: View {
  let model: DayViewModel
  /// 오늘 날짜. 행의 미루기 대상을 정한다(`PostponePlan`).
  let today: CalendarDate
  private let selection: Binding<UUID?>?
  /// 선택 바인딩이 있을 때 지금 고른 행(`DayListView`와 같은 이유로 만들 때 한 번 읽어 둔다).
  private let selectedID: UUID?
  /// 위 화면(빠른 메모 시트)이 떠 있어 오류 알림을 미뤄야 하는지(`PhoneRoot`·`MacRoot`가 건다).
  @Environment(\.defersErrorAlert) private var defersErrorAlert
  @Environment(\.scenePhase) private var scenePhase
  /// "끝낸 일"을 펼쳤는지. 저장하지 않는다(화면을 다시 만들면 접힘).
  @State private var isDoneExpanded = false

  /// 줄 사이 구분선의 왼쪽 들여쓰기: 체크 칸 폭과 그 오른쪽 간격(`DayListView`와 같다).
  private static var hairlineInset: CGFloat { DesignTokens.Size.hitTarget + DesignTokens.Space.sm }

  init(model: DayViewModel, today: CalendarDate, selection: Binding<UUID?>? = nil) {
    self.model = model
    self.today = today
    self.selection = selection
    selectedID = selection?.wrappedValue
  }

  var body: some View {
    list
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      // 스택 바깥에 칠하면 스택 루트의 시스템 배경이 가린다. 내용을 창 전체로 늘리고 안전 영역까지 칠한다.
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
      .onDisappear { model.settle() }
      .onChange(of: scenePhase) { _, phase in
        if phase == .active { model.settle() }
      }
      // 빠른 메모 시트가 떠 있는 동안은 알림을 미룬다. 시트 밑에서 알림이 뜨려 하면 SwiftUI가 시트를 닫아 적던 글을 잃는다.
      // 시트가 닫힌 뒤에도 오류가 남아 있으면 그때 뜬다.
      .alert(
        "문제가 생겼어요",
        isPresented: Binding(
          get: { model.errorMessage != nil && !defersErrorAlert }, set: { if !$0 { model.dismissError() } })
      ) {
        Button("확인", role: .cancel) {}
      } message: {
        Text(model.errorMessage ?? "")
      }
  }

  /// 선택 바인딩이 있을 때만 `List(selection:)`로 그린다(iOS의 `NavigationLink` 행은 선택과 섞이면 동작이 달라진다).
  @ViewBuilder
  private var list: some View {
    if let selection {
      List(selection: selection) { rows }
    } else {
      List { rows }
    }
  }

  @ViewBuilder
  private var rows: some View {
    let briefing = model.briefing

    // 날짜를 막 바꿔 아직 읽는 중이면 문장을 비운다("오늘 잡힌 일이 없어요"로 잘못 읽히지 않게).
    if model.isSettled {
      BriefingSummaryLine(briefing.message)
        // 위로는 머리(제목·날짜)에 붙고, 아래로는 첫 섹션 머리글과 떨어진다.
        .padding(.top, DesignTokens.Space.xs)
        .padding(.bottom, DesignTokens.Space.sm)
        .listRowInsets(Self.rowInsets)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .selectionDisabled()
    }

    if !briefing.overdue.isEmpty {
      Section {
        ForEach(briefing.overdue) { item in
          row(item, isLast: item.id == briefing.overdue.last?.id)
        }
      } header: {
        PinnedSectionHeader { StatusSectionHeader("밀린 일", count: briefing.overdueCount) }
          .listRowInsets(Self.rowInsets)
      }
    }

    if !briefing.remaining.isEmpty || !briefing.candidates.isEmpty {
      Section {
        ForEach(briefing.remaining) { item in
          row(item, isLast: item.id == briefing.remaining.last?.id && briefing.candidates.isEmpty)
        }
        ForEach(briefing.candidates) { routine in
          CandidateRow(
            routine: routine,
            onAccept: { Task { await model.accept(routine) } },
            onSkip: { Task { await model.skip(routine) } }
          )
          .listRowInsets(Self.rowInsets)
          .listRowSeparator(.hidden)
          .listRowBackground(DesignTokens.Palette.canvas)
          // 후보 행도 `Routine.id`로 자동 태그되어 선택될 수 있다. 선택되면 상세 칸이 낯선 id를 받으므로 막는다.
          .selectionDisabled()
        }
      } header: {
        PinnedSectionHeader { StatusSectionHeader("오늘 남은 일", count: briefing.remainingCount) }
          .listRowInsets(Self.rowInsets)
      }
    }

    if !briefing.done.isEmpty {
      Section {
        if isDoneExpanded {
          ForEach(briefing.done) { item in
            row(item, isLast: item.id == briefing.done.last?.id)
          }
        }
      } header: {
        PinnedSectionHeader {
          StatusSectionHeader("끝낸 일", count: briefing.doneCount, isExpanded: isDoneExpanded) {
            isDoneExpanded.toggle()
          }
        }
        .listRowInsets(Self.rowInsets)
      }
    }

    TodaySummarySlot()
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
      .selectionDisabled()
  }

  /// 행 좌우 안쪽 여백 16(선택 면이 좌우로 8 더 나오므로 부모 여백은 8 이상이어야 한다).
  private static var rowInsets: EdgeInsets {
    EdgeInsets(top: 0, leading: DesignTokens.Space.md, bottom: 0, trailing: DesignTokens.Space.md)
  }

  /// 길게 눌러 여는 메뉴의 항목. iOS의 컨텍스트 메뉴는 `.iconOnly`를 무시하고 글자와 아이콘을 함께 그리므로(`DayListView`와 같다)
  /// 처음부터 글자+아이콘으로 쓴다. iOS는 설명이 있는 접근성 이름("내일로 미루기"), 맥은 짧은 제목("내일로")이다.
  @ViewBuilder
  private func menuButton(_ action: AppAction, role: ButtonRole? = nil, perform: @escaping () -> Void) -> some View {
    Button(role: role, action: perform) {
      #if os(iOS)
        Label(action.accessibilityLabel, systemImage: action.symbolName)
      #else
        Label(action.title, systemImage: action.symbolName)
      #endif
    }
  }

  /// 공백뿐인 메모는 메모 없음으로 본다(`TodoRow`와 같은 기준).
  private func hasMemo(_ todo: Todo) -> Bool {
    todo.memo?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
  }

  @ViewBuilder
  private func row(_ item: TodayBriefing.Row, isLast: Bool) -> some View {
    let todo = item.todo
    // 첫 빠른 미루기가 스와이프와 메뉴의 "미루기"다(지난 날짜면 오늘로, 아니면 그 날짜의 다음 날로).
    let postpone = PostponePlan.make(todoDate: todo.date, today: today).quick[0]
    let content = BriefingRow(
      title: todo.title, isDone: todo.isDone, hasMemo: hasMemo(todo), colorHex: item.category?.color,
      detail: BriefingRowDetail(date: item.isPast ? todo.date : nil, categoryName: item.category?.name),
      isSelected: selectedID == todo.id
    ) {
      Task { await model.toggle(todo.id) }
    }
    .overlay(alignment: .bottom) {
      if !isLast { Hairline(leadingInset: Self.hairlineInset) }
    }

    Group {
      if selection == nil {
        // 보이는 글자 오른쪽의 기본 화살표(›)가 디자인과 맞지 않아 투명한 링크를 행 뒤에 깐다. 행 전체를 누르면 상세로 간다.
        // 눌러서 상세가 열린다는 것을 알리려고 행에 버튼 특성을 더한다(체크 토글은 따로 남는다).
        content
          .accessibilityAddTraits(.isButton)
          .background { NavigationLink(value: todo.id) { EmptyView() }.opacity(0) }
      } else {
        content.tag(todo.id)
      }
    }
    .swipeActions(edge: .leading) {
      Button {
        Task { await model.postpone(todo.id, to: postpone.date) }
      } label: {
        // 스와이프 버튼은 아이콘만 그린다. 이름은 `Label`의 제목이 접근성 이름이 된다.
        Label(postpone.action.accessibilityLabel, systemImage: postpone.action.symbolName)
          .labelStyle(.iconOnly)
      }
      .tint(DesignTokens.Palette.brand)
    }
    .swipeActions(edge: .trailing) {
      Button(role: .destructive) {
        Task { await model.delete(todo.id) }
      } label: {
        Label(AppAction.delete.accessibilityLabel, systemImage: AppAction.delete.symbolName)
          .labelStyle(.iconOnly)
      }
      // 스와이프 버튼의 아이콘은 시스템이 흰색으로 그려 색을 못 바꾼다. 밝은 danger 바탕에는 대비가 3:1 아래라
      // 디자인의 삭제 버튼 바탕(dangerSoft)을 쓴다.
      .tint(DesignTokens.Palette.dangerSoft)
    }
    .contextMenu {
      menuButton(postpone.action) { Task { await model.postpone(todo.id, to: postpone.date) } }
      menuButton(.delete, role: .destructive) { Task { await model.delete(todo.id) } }
    }
    .listRowInsets(Self.rowInsets)
    .listRowSeparator(.hidden)
    .listRowBackground(DesignTokens.Palette.canvas)
  }
}
