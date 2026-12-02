import SwiftUI
import ThinkTodoCore

/// 루틴을 고친다: 제목, 메모, 카테고리, 요일(기본 매일), 시작일(기본 오늘), 켜기/끄기. 시트 안에서 열리고, 저장하면 닫힌다.
/// 제목·요일 같은 입력 규칙은 코어가 검사하고, 거절하면 알림만 뜨고 시트는 열려 있다.
/// 맥은 시트가 아니라 루틴 모달 안의 편집 화면이다: 머리(‹ 루틴 · 제목 · 저장)가 이 화면에 있고, 저장하거나 뒤로 가면 `onClose`가 목록으로 돌려보낸다.
struct RoutineEditView: View {
  let model: ManageViewModel
  /// 시트를 열 때 받은 값. 저장은 여기서 사용자가 바꾼 칸만 반영한다(그 사이 동기화로 들어온 다른 기기의 변경을 되돌리지 않게).
  let original: Routine
  @State private var draft: Routine
  @State private var memo: String
  /// 열 때 이미 있던 루틴인가. 열 때 한 번만 정한다(`init`은 부모가 다시 그릴 때마다 불리지만 `State`의 처음 값만 쓰인다).
  /// 열린 뒤 다른 기기가 지워도 새로 만들기로 바뀌어 지워진 것을 되살리지 않게 한다.
  @State private var existedWhenOpened: Bool
  #if os(macOS)
    /// 저장했거나 뒤로 갈 때 목록으로 돌아간다(맥 모달이 정한다).
    let onClose: () -> Void
    @FocusState private var titleFocused: Bool
    /// 메모 칸에 포커스가 있는가. 화면이 들어오는 사이 사용자가 메모를 먼저 눌렀으면 제목으로 포커스를 끌어오지 않는 데 쓴다.
    @FocusState private var memoFocused: Bool
    /// 저장이 끝나기 전에 return과 저장 단추가 겹쳐 눌려도 한 번만 저장한다.
    @State private var isSaving = false
  #else
    @Environment(\.dismiss) private var dismiss
  #endif

  init(model: ManageViewModel, routine: Routine, onClose: @escaping () -> Void = {}) {
    self.model = model
    original = routine
    _draft = State(initialValue: routine)
    _memo = State(initialValue: routine.memo ?? "")
    _existedWhenOpened = State(initialValue: model.routines.contains { $0.id == routine.id })
    #if os(macOS)
      self.onClose = onClose
    #endif
  }

  private var isNew: Bool { !model.routines.contains { $0.id == draft.id } }

  #if os(macOS)
    var body: some View {
      VStack(spacing: 0) {
        MacEditHeader(
          modal: .routines, isNew: !existedWhenOpened, canSave: ManageEditRules.canSave(text: draft.title),
          onBack: onClose, onSave: saveAndClose)
        Hairline()
        ScrollView {
          VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
            card
            // 새 항목에는 지울 것이 없다. 지운 뒤에는 목록으로 돌아간다(코어가 거절해 아직 있으면 알림만 뜨고 남는다).
            if existedWhenOpened {
              MacDeleteButton(
                dialogTitle: "루틴을 지울까요?", confirmTitle: "\(original.title) 지우기",
                message: "이미 받아들인 할 일은 그대로 남습니다.", onDelete: deleteAndClose)
            }
          }
          .padding(.horizontal, MacModal.sideInset)
          .padding(.top, DesignTokens.Space.md)
          .padding(.bottom, MacModal.sideInset)
        }
      }
      .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
      .task {
        // 들어올 때 제목 칸에 포커스를 준다. 새 항목은 빈 칸이고, 기존 항목은 커서가 글 끝에 있다.
        // 기다리는 사이 화면이 닫혔거나(취소) 사용자가 메모에 먼저 포커스를 줬으면 아무것도 하지 않는다.
        try? await Task.sleep(for: MacEditFocus.delay)
        guard
          MacEditFocus.shouldGrabFocus(isCancelled: Task.isCancelled, otherFieldFocused: memoFocused)
        else { return }
        titleFocused = true
        if MacEditFocus.placesCaretAtEnd(isNew: !existedWhenOpened) {
          await Task.yield()
          guard !Task.isCancelled else { return }
          MacEditFocus.moveCaretToEnd()
        }
      }
      .task { await model.load() }
      .manageErrorAlert(model)
    }

    /// 저장하고 목록으로 돌아간다. 코어가 거절하면 알림만 뜨고 이 화면에 남는다.
    private func saveAndClose() {
      guard !isSaving, ManageEditRules.canSave(text: draft.title) else { return }
      isSaving = true
      var next = draft
      next.memo = memo
      Task {
        let saved = await model.save(routine: next, editing: existedWhenOpened ? original : nil)
        isSaving = false
        if saved { onClose() }
      }
    }

    /// 확인을 거친 뒤에 지우고 목록으로 돌아간다.
    private func deleteAndClose() {
      Task {
        await model.delete(routine: original.id)
        if !model.routines.contains(where: { $0.id == original.id }) { onClose() }
      }
    }
  #else
    var body: some View {
      ScrollView {
        card
          .padding(DesignTokens.Space.md)
      }
      .scrollDismissesKeyboard(.interactively)
      .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
      .navigationTitle(isNew ? "새 루틴" : "루틴")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("취소") { dismiss() }
            .toolbarTextButton(.regular)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("저장") {
            var next = draft
            next.memo = memo
            Task { if await model.save(routine: next, editing: existedWhenOpened ? original : nil) { dismiss() } }
          }
          .toolbarTextButton(.primary)
        }
      }
      .task { await model.load() }
      .manageErrorAlert(model)
    }
  #endif

  private var card: some View {
    SurfaceCard {
      VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
        titleField
        memoField
        CategoryPickerRow(categories: model.categories, selection: categorySelection)
        Hairline()
        weekdayChoices
        Hairline()
        DatePicker("시작일", selection: startDate, displayedComponents: .date)
          .environment(\.locale, Locale(identifier: "ko_KR"))
          .tint(DesignTokens.Palette.brandBright)
          .formRowStyle()
        Hairline()
        Toggle("켜기", isOn: $draft.isActive)
          .tint(DesignTokens.Palette.brand)
          .formToggleStyle()
      }
    }
  }

  @ViewBuilder
  private var titleField: some View {
    #if os(macOS)
      // return은 제목 칸에서만 저장이다. 메모는 여러 줄이라 return이 줄바꿈이고, 저장은 ⌘return이다.
      UnderlineField("제목", text: $draft.title, focus: $titleFocused)
        .onSubmit(saveAndClose)
    #else
      UnderlineField("제목", text: $draft.title)
    #endif
  }

  @ViewBuilder
  private var memoField: some View {
    #if os(macOS)
      MemoField(text: $memo, focus: $memoFocused)
    #else
      MemoField(text: $memo)
    #endif
  }

  /// 월~일 일곱 캡슐. 칸마다 `hitTarget`(터치 44, 맥 32) 영역에 `controlCompact`(터치 36, 맥 28) 캡슐을 2 안쪽으로 놓고 칸 사이 간격은 0이다
  /// (SE의 카드 안쪽 폭 311에 7칸 x 44가 들어가려면 간격이 없어야 한다). 켠 요일은 brand 면, 끈 요일은 raised 면.
  private var weekdayChoices: some View {
    VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
      FormCaption("요일")
        .padding(.top, DesignTokens.Space.xs)
      HStack(spacing: 0) {
        ForEach(Array(RoutineListView.weekdayNames.enumerated()), id: \.offset) { index, name in
          let weekday = index + 1
          let isOn = draft.weekdays.contains(weekday)
          Button { toggle(weekday) } label: {
            Text(name)
              .font(DesignTokens.Typography.label)
              .foregroundStyle(isOn ? DesignTokens.Palette.onBrand : DesignTokens.Palette.textSecondary)
              .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.controlCompact)
              .background(isOn ? DesignTokens.Palette.brand : DesignTokens.Palette.raised, in: Capsule())
              .padding(2)
              .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hitTarget)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel("\(name)요일")
          .accessibilityAddTraits(isOn ? .isSelected : [])
        }
      }
    }
  }

  /// 저장된 카테고리가 목록에 없으면(삭제됨 등) 미분류로 보이되, 사용자가 바꾸기 전에는 저장된 값을 건드리지 않는다.
  private var categorySelection: Binding<UUID?> {
    Binding(
      get: { model.categories.contains { $0.id == draft.categoryId } ? draft.categoryId : nil },
      set: { draft.categoryId = $0 })
  }

  private var startDate: Binding<Date> {
    Binding(
      get: { draft.startDate.startOfDay ?? .now },
      set: { draft.startDate = CalendarDate($0) })
  }

  /// 요일을 켜고 끈다. 계약이 오름차순·중복 없음을 요구하므로 늘 정렬한 값으로 둔다.
  private func toggle(_ weekday: Int) {
    var days = Set(draft.weekdays)
    if days.contains(weekday) { days.remove(weekday) } else { days.insert(weekday) }
    draft.weekdays = days.sorted()
  }
}
