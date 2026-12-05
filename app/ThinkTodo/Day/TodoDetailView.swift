import SwiftUI
import ThinkTodoCore

/// 할 일 상세: 카드 한 장에 제목, 카테고리, 메모, 그 아래 내일로·미루기·삭제. 화면을 떠나거나 앱이 비활성이 될 때 저장한다.
/// iOS는 제목이나 메모에 포커스가 있는 동안만 내비게이션 바 오른쪽에 "저장"이 나타나고, 누르면(제목에서 return도 같다) 저장하고 키보드를 내린다. 화면은 닫지 않는다.
/// 맥은 모달 시트(`MacDetailSheet`)로 열리고, 그 안에서는 ×·"완료"·esc가 저장하고 닫는다(아래 `closeAfterSaving`).
///
/// 저장은 사용자가 바꾼 필드(`baseline`과 다른 것)만 저장소의 현재 기록에 반영한다. 화면을 여는 사이 낡아 버린 사본으로
/// 기록 전체를 덮어쓰면 다른 기기의 변경(완료, 날짜)을 되돌리기 때문이다.
struct TodoDetailView: View {
  let model: DayViewModel
  let todo: Todo
  /// 화면을 닫는다. 어떻게 닫을지(스택에서 빼기, 시트 내리기)는 쓰는 쪽이 정한다.
  let onClose: () -> Void

  /// 화면이 열렸을 때(또는 마지막으로 저장했을 때) 사용자가 본 값. 이것과 입력값의 차이가 사용자가 바꾼 것이다.
  @State private var baseline: Todo
  @State private var title: String
  @State private var memo: String
  @State private var categoryId: UUID?
  /// 삭제를 시작했는가. 켜져 있으면 저장하지 않는다(삭제 뒤 `onDisappear`가 도는 저장이 "이미 삭제된 할 일" 알림을 띄우지 않게).
  @State private var isDeleting = false
  @Environment(\.scenePhase) private var scenePhase
  /// 제목 칸에 포커스가 있는가. 맥은 시트가 열릴 때 제목에 포커스를 주는 데, iOS는 "저장"을 보일지 정하는 데 쓴다.
  @FocusState private var titleFocused: Bool
  /// 메모 칸에 포커스가 있는가. 맥은 시트가 올라오는 사이 사용자가 메모를 먼저 눌렀으면 제목으로 포커스를 끌어오지 않는 데, iOS는 "저장"을 보일지 정하는 데 쓴다.
  @FocusState private var memoFocused: Bool
  #if os(iOS)
    /// "저장"이 저장을 기다리는 중인지. 연달아 눌러도 한 번만 돌게 한다.
    @State private var isEndingEdit = false
  #endif
  #if os(macOS)
    /// 저장하고 닫는 길(×, "완료", esc, 제목에서 return, ⌘return)이 이미 시작됐는가. 한 번만 돈다.
    @State private var isClosing = false
    /// 미루기 날짜 고르기 팝오버가 읽을 달 모델을 만든다(받은 날이 속한 달을 보여 준다). 사이드바의 달과 따로다.
    private let makePostponeMonth: (CalendarDate) -> MonthViewModel
  #endif

  #if os(macOS)
    init(
      model: DayViewModel, todo: Todo, makePostponeMonth: @escaping (CalendarDate) -> MonthViewModel,
      onClose: @escaping () -> Void
    ) {
      self.model = model
      self.todo = todo
      self.makePostponeMonth = makePostponeMonth
      self.onClose = onClose
      _baseline = State(initialValue: todo)
      _title = State(initialValue: todo.title)
      _memo = State(initialValue: todo.memo ?? "")
      _categoryId = State(initialValue: todo.categoryId)
    }
  #else
    init(model: DayViewModel, todo: Todo, onClose: @escaping () -> Void) {
      self.model = model
      self.todo = todo
      self.onClose = onClose
      _baseline = State(initialValue: todo)
      _title = State(initialValue: todo.title)
      _memo = State(initialValue: todo.memo ?? "")
      _categoryId = State(initialValue: todo.categoryId)
    }
  #endif

  var body: some View {
    content
      .onDisappear(perform: saveInBackground)
      .onChange(of: scenePhase) { _, phase in
        if phase != .active { saveInBackground() }
      }
  }

  /// iOS는 내비게이션 바에 제목을 두고, 입력 중일 때만 오른쪽에 "저장"을 둔다. 맥은 시트라 바가 없어, 맨 위에 날짜와 닫기(×)를 둔다(`macSheet`).
  /// 내일로·미루기·삭제는 두 플랫폼 모두 카드(맥은 시트) 아래 한 줄에 있다.
  @ViewBuilder
  private var content: some View {
    #if os(macOS)
      macSheet
    #else
      form
        .navigationTitle("상세")
        .navigationBarTitleDisplayMode(.inline)
        .canvasNavigationBar()
        .toolbar {
          // 항목 자체를 조건으로 둔다(시스템이 막대 항목마다 캡슐을 그려서, 버튼만 숨기면 빈 캡슐이 남을 수 있다).
          if titleFocused || memoFocused {
            ToolbarItem(placement: .confirmationAction) {
              Button("저장") { Task { await saveAndEndEditing() } }
                .toolbarTextButton(.primary)
            }
          }
        }
    #endif
  }

  #if os(iOS)
    private var form: some View {
      KeyboardDismissScrollView {
        VStack(spacing: DesignTokens.Space.md) {
          SurfaceCard {
            VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
              // 제목에서 return은 저장하고 키보드를 내린다(메모에서는 줄바꿈이다).
              UnderlineField("제목", text: $title, focus: $titleFocused)
                .onSubmit { Task { await saveAndEndEditing() } }
              CategoryPickerRow(categories: categoryChoices, selection: categorySelection)
              MemoField(text: $memo, focus: $memoFocused)
            }
          }
          HStack(spacing: DesignTokens.Space.xs) {
            PostponeMenu(date: todo.date, today: CalendarDate.today()) { target in Task { await postpone(to: target) } }
            Spacer(minLength: 0)
            IconButton(.delete, tone: .danger) { Task { await deleteTodo() } }
          }
        }
        .padding(DesignTokens.Space.md)
      }
      .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    }

    /// 저장하고 키보드를 내린다. 화면은 닫지 않는다. "저장"과 제목의 return이 이 길로 온다.
    private func saveAndEndEditing() async {
      // 저장을 기다리는 동안 또 눌러도 한 번만 저장한다.
      guard !isEndingEdit else { return }
      isEndingEdit = true
      defer { isEndingEdit = false }
      let wasTitleFocused = titleFocused
      let wasMemoFocused = memoFocused
      let submittedTitle = title
      let titleRejected = await save()
      // 제목만 거절되면(빈 제목) 이 화면에는 알림이 없으니, 칸을 저장된 제목으로 되돌려 거절된 것을 보인다.
      // 기다리는 사이 제목을 더 고쳤으면 그 글자는 건드리지 않는다. 저장 자체가 안 됐으면 적은 글자를 둔다.
      if titleRejected, title == submittedTitle { title = baseline.title }
      // 기다리는 사이 다른 칸으로 옮겨 적고 있으면 키보드를 내리지 않는다.
      guard titleFocused == wasTitleFocused, memoFocused == wasMemoFocused else { return }
      titleFocused = false
      memoFocused = false
    }
  #endif

  #if os(macOS)
    /// 맥의 시트: 폭 480, 높이는 내용에 맞추되 520까지, `surface` 바탕(둥근 모서리와 시트 바탕은 `MacRoot`의 `.sheet`가 건다).
    /// 바깥 여백 20, 블록 사이 16. 위에서 아래로 머리(날짜·×), 제목, 카테고리, 메모, 아래 줄(삭제·미루기·완료).
    private var macSheet: some View {
      VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
        macHeader
        UnderlineField("제목", text: $title, focus: $titleFocused, font: DesignTokens.Typography.leadStrong)
          // 제목에서 return은 저장하고 닫는다(메모에서는 줄바꿈이다).
          .onSubmit { Task { await closeAfterSaving() } }
        CategoryPickerRow(categories: categoryChoices, selection: categorySelection)
        MemoField(text: $memo, minLines: 4, maxLines: 10, focus: $memoFocused)
        macBottomRow
      }
      .padding(DesignTokens.Space.lg)
      .frame(width: Self.macSheetWidth)
      .frame(maxHeight: Self.macSheetMaxHeight)
      .background { DesignTokens.Palette.surface.ignoresSafeArea() }
      // ⌘return은 어디에서든(메모 안에서도) 저장하고 닫는다.
      .background {
        Button("저장") { Task { await closeAfterSaving() } }
          .keyboardShortcut(.return, modifiers: .command)
          .opacity(0)
          .frame(width: 0, height: 0)
          .accessibilityHidden(true)
      }
      .task {
        // 시트가 올라와 키 창이 된 뒤에 제목 칸에 포커스를 주고, 커서는 글 끝에 둔다(전체 선택이 아니다).
        // 기다리는 사이 시트가 닫혔거나(취소) 사용자가 메모에 먼저 포커스를 줬으면 아무것도 하지 않는다.
        try? await Task.sleep(for: MacEditFocus.sheetDelay)
        guard
          MacEditFocus.shouldGrabFocus(isCancelled: Task.isCancelled, otherFieldFocused: memoFocused)
        else { return }
        titleFocused = true
        await Task.yield()
        guard !Task.isCancelled else { return }
        MacEditFocus.moveCaretToEnd()
      }
      // 시트가 떠 있는 동안 보드의 알림은 미뤄져 있어, 이 시트의 모델이 낸 오류는 여기서 알린다.
      .alert(
        "문제가 생겼어요",
        isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
      ) {
        Button("확인", role: .cancel) {}
      } message: {
        Text(model.errorMessage ?? "")
      }
    }

    /// 시트 폭. 빠른 메모 시트와 같은 틀이다.
    static let macSheetWidth: CGFloat = 480
    /// 시트 높이의 상한. 메모가 10줄을 넘으면 메모 칸 안에서 스크롤한다.
    static let macSheetMaxHeight: CGFloat = 520

    /// 머리: 왼쪽에 그 할 일의 날짜, 오른쪽에 ×(esc도 같다). "할 일" 같은 제목은 두지 않는다.
    private var macHeader: some View {
      HStack(spacing: DesignTokens.Space.xs) {
        Text(MacText.fullDay(todo.date))
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textMuted)
        Spacer(minLength: DesignTokens.Space.md)
        IconButton(.close) { Task { await closeAfterSaving() } }
          .keyboardShortcut(.cancelAction)
          // 클릭 영역이 글리프 밖으로 번진 만큼 오른쪽으로 내어, 아이콘 글리프가 오른쪽 20에 앉게 한다.
          .padding(.trailing, -DesignTokens.Density.current.iconTrailingBleed)
      }
    }

    /// 아래 줄: 왼쪽부터 삭제, 미루기(빠른 아이콘 + "미루기"), 맨 오른쪽에 "완료"(return).
    private var macBottomRow: some View {
      HStack(spacing: DesignTokens.Space.xs) {
        IconButton(.delete, tone: .danger) { Task { await deleteTodo() } }
        PostponeMenu(date: todo.date, today: CalendarDate.today(), makePickerMonth: makePostponeMonth) { target in
          Task { await postpone(to: target) }
        }
        Spacer(minLength: DesignTokens.Space.md)
        Button("완료") { Task { await closeAfterSaving() } }
          .buttonStyle(.app(.primary, size: .medium))
          .keyboardShortcut(.defaultAction)
      }
    }

    /// 저장하고 닫는다. ×·"완료"·esc·제목의 return·⌘return이 모두 이 길로 온다. 두 번 눌려도 한 번만 돈다.
    private func closeAfterSaving() async {
      guard !isClosing else { return }
      isClosing = true
      await save()
      onClose()
    }
  #endif

  /// 삭제되지 않은 카테고리 전부(그날 할 일이 없는 것도 포함).
  private var categoryChoices: [TodoCategory] { model.categories }

  /// 저장된 카테고리가 목록에 없으면(삭제됨 등) 미분류로 보이되, 사용자가 바꾸기 전에는 저장된 값을 건드리지 않는다.
  private var categorySelection: Binding<UUID?> {
    Binding(
      get: { categoryChoices.contains { $0.id == categoryId } ? categoryId : nil },
      set: { categoryId = $0 })
  }

  /// 입력 중이던 제목·메모를 먼저 저장하고 옮긴다. 옮기면 이 날에서 사라지므로 화면을 닫는다.
  private func postpone(to target: CalendarDate) async {
    await save()
    guard await model.postpone(todo.id, to: target) else { return }
    onClose()
  }

  /// 지우고 화면을 닫는다. 저장을 건너뛰어야 하므로 `isDeleting`은 지우기를 기다리기 전에 켠다
  /// (지우기 안의 다시 읽기가 끝나는 순간 상위 화면이 이 뷰를 치워 `onDisappear`가 돈다).
  /// 지우지 못했으면(알림은 이미 떴다) 플래그를 되돌리고 화면을 그대로 둔다.
  private func deleteTodo() async {
    guard !isDeleting else { return }
    isDeleting = true
    await model.delete(todo.id)
    if model.todo(id: todo.id) != nil {
      isDeleting = false
      return
    }
    onClose()
  }

  /// 화면을 떠나거나 앱이 비활성이 될 때의 저장. 삭제 중이면 하지 않는다.
  private func saveInBackground() {
    guard !isDeleting else { return }
    Task { await save() }
  }

  /// 돌려주는 값은 "제목만 거절됐는가"다(원래 제목으로 다시 저장한 것이 받아들여졌을 때 참).
  @discardableResult
  private func save() async -> Bool {
    guard !isDeleting else { return false }
    let base = baseline
    var edited = base
    edited.title = title
    edited.memo = memo
    edited.categoryId = categoryId
    if await model.save(from: base, to: edited) {
      baseline = edited
      return false
    }
    guard edited.title != base.title else { return false }
    // 제목이 거절돼도(알림은 이미 떴다) 메모와 카테고리는 잃지 않게 원래 제목으로 다시 저장한다.
    edited.title = base.title
    guard await model.save(from: base, to: edited) else { return false }
    baseline = edited
    return true
  }
}
