import SwiftUI
import ThinkTodoCore

/// 빠른 메모의 본문. 아이폰은 시트(`QuickMemoSheet`)가, 맥은 `MacRoot`의 시트가 이 본문을 담는다. 오늘 할 일 하나를 적는 입력 캡슐과 카테고리 칩 줄이다.
/// 위에 제목 "빠른 메모"와 닫기 컨트롤(아이폰은 글자 버튼 "완료", 맥은 닫기 아이콘과 esc: 적던 글이 있으면 저장하고 닫는다),
/// 그 아래 입력 캡슐(오른쪽 보내기 버튼), 카테고리 칩 줄, 안내 한 줄이다.
/// return이나 보내기로 오늘 날짜와 고른 카테고리로 추가한다. 추가한 뒤 닫을지는 `closeRule`이 정한다(`QuickMemoPresentation`).
/// 이어 적기(`.staysOpen`)는 입력만 비우고 고른 카테고리와 포커스를 둔 채 열어 둔다. 실패하면 글을 남긴 채 열어 둔다.
/// 적던 글이 있으면 끌어 닫을 수 없고 "완료"(닫기)로만 닫는다(저장에 실패하면 열어 둔 채 글을 남긴다). 판단은 `QuickMemoDraft`다.
/// 추가는 오늘 탭과 같은 뷰모델의 `addTodo`를 거친다. 닫는 일 자체는 쓰는 쪽이 한다(`onClose`).
struct QuickMemoForm: View {
  /// 오늘 탭의 뷰모델. 오늘 날짜의 할 일이 들어가고, 카테고리 칩 목록도 여기서 읽는다.
  let model: DayViewModel
  /// 열어 달라는 요청이 올 때마다 바뀌는 값(`PhoneRoot`·`MacRoot`가 올린다). 바뀌면 입력에 포커스를 준다. 이미 열려 있을 때 또 와도 다시 포커스를 받는다.
  let focusToken: Int
  /// 추가한 뒤 닫을지.
  let closeRule: QuickMemoCloseRule
  /// 닫아 달라는 요청. "완료"·닫기·(`.closesAfterAdd`의) 추가가 저장을 마친 뒤에 부른다.
  let onClose: () -> Void

  /// 요청을 받은 뒤 포커스를 주기까지 기다리는 시간. 시트가 자리 잡은 뒤여야 키보드가 붙는다.
  private static let focusDelay: Duration = .milliseconds(350)

  @Environment(\.scenePhase) private var scenePhase

  @State private var text = ""
  /// 고른 카테고리(nil이면 미분류).
  @State private var categoryId: UUID?
  /// 저장하는 중인 작업. 있는 동안 보내기와 "완료"가 같은 글을 두 번 넣지 않는다. 저장 중에 "완료"를 누르면 이 작업이 끝나길 기다린다.
  @State private var savingTask: Task<Bool, Never>?
  /// 이 본문에서 낸 저장이 실패했을 때의 알림 문구. 뷰모델의 오류는 여기로 옮기고 지워, 오늘 목록의 알림과 겹치지 않게 한다.
  @State private var saveError: String?
  /// 포커스를 주어야 하는데 아직 못 준 상태. 잠금화면에서 열리면 토큰이 먼저 오고 화면은 나중에 활성이 되므로, 활성이 될 때까지 들고 있는다.
  @State private var focusPending = false
  @FocusState private var isFocused: Bool

  private var isBlank: Bool {
    QuickMemoDraft.isBlank(text)
  }

  /// 칩 줄 높이. 보이는 칩(32)이 터치 영역(터치 44, 맥 32)보다 크면 칩 높이를 따른다.
  private var chipRowHeight: CGFloat {
    max(CategoryChoiceChip.height, DesignTokens.Size.hitTarget)
  }

  /// 칩 줄의 위아래 간격. 칩 줄 안에서 칩 위아래에 남는 여유만큼 줄여, 눈에 보이는 간격이 16이 되게 한다(터치는 6씩 줄어 10).
  private var chipGap: CGFloat {
    DesignTokens.Space.md - (chipRowHeight - CategoryChoiceChip.height) / 2
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      inputCapsule
        .padding(.horizontal, DesignTokens.Space.md)
        .padding(.top, DesignTokens.Space.md)
      categoryChips
        .padding(.top, chipGap)
      Text("오늘 할 일에 바로 들어가요.")
        .font(DesignTokens.Typography.fixedOnMac(.caption, size: 12))
        .foregroundStyle(DesignTokens.Palette.textMuted)
        .padding(.horizontal, DesignTokens.Space.md)
        .padding(.top, chipGap)
        .padding(.bottom, DesignTokens.Space.md)
    }
    .padding(.top, DesignTokens.Space.lg)
    .onChange(of: focusToken, initial: true) { _, _ in
      focusPending = true
      focusIfPending()
    }
    // 잠금화면에서 열리면 토큰이 먼저 오고 화면은 나중에 활성이 된다. 활성이 된 뒤에 포커스를 준다.
    .onChange(of: scenePhase) { _, _ in focusIfPending() }
    // 적던 글이 있으면 끌어 닫지 못하게 해 "완료"(저장)로만 닫게 한다. 저장에 실패해도 글을 잃지 않는다.
    .interactiveDismissDisabled(QuickMemoDraft.blocksInteractiveDismiss(text: text, isSaving: savingTask != nil))
    // 위 막음을 지나 본문이 사라지는 경우(코드로 내려질 때)를 위한 안전장치다. "완료"와 `.closesAfterAdd`의 보내기는 저장 뒤 입력을 비우고 닫아 여기서는 빈 글이다.
    .onDisappear(perform: saveDraftOnDisappear)
    .alert(
      "문제가 생겼어요",
      isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })
    ) {
      Button("확인", role: .cancel) {}
    } message: {
      Text(saveError ?? "")
    }
  }

  // MARK: - 머리

  private var header: some View {
    HStack {
      Text("빠른 메모")
        .font(DesignTokens.Typography.fixedOnMac(.body, size: 14, weight: .medium))
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
      finishControl
    }
    .padding(.leading, DesignTokens.Space.md)
    .padding(.trailing, headerTrailingInset)
  }

  #if os(iOS)
    /// 아이폰은 글자 버튼 "완료"가 있어 오른쪽도 16이다.
    private var headerTrailingInset: CGFloat { DesignTokens.Space.md }

    private var finishControl: some View {
      Button(action: finish) {
        // 터치 영역(44)은 레이블 안에 둔다. 버튼 밖에 두면 글자 둘레만 눌린다.
        Text("완료")
          .font(.system(.subheadline))
          .foregroundStyle(DesignTokens.Palette.brandBright)
          .padding(.horizontal, DesignTokens.Space.xxs)
          .frame(minHeight: DesignTokens.Size.hitTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }
  #else
    /// 아이콘 버튼의 터치 영역이 글리프 밖으로 번진 만큼 줄여, 아이콘 글리프가 오른쪽 16에 앉게 한다(`InspectorHeader`와 같다).
    private var headerTrailingInset: CGFloat {
      DesignTokens.Space.md - DesignTokens.Density.current.iconTrailingBleed
    }

    /// 맥은 닫기 아이콘. 적던 글이 있으면 저장하고 닫는다. esc도 같은 길로 닫아, 막아 둔 끌어 닫기(`interactiveDismissDisabled`)가 글을 잃게 하지 않는다.
    private var finishControl: some View {
      IconButton(.close, perform: finish)
        .keyboardShortcut(.cancelAction)
    }
  #endif

  // MARK: - 입력

  private var inputCapsule: some View {
    HStack(spacing: 10) {
      TextField("할 일 추가", text: $text, prompt: Text("할 일 추가").foregroundStyle(DesignTokens.Palette.textMuted))
        .textFieldStyle(.plain)
        .font(DesignTokens.Typography.fixedOnMac(.callout, size: 14))
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .tint(DesignTokens.Palette.brandBright)
        .submitLabel(.done)
        .onSubmit(submit)
        .focused($isFocused)
        #if os(macOS)
          // 포커스는 캡슐 테두리로 보인다. 시스템 포커스 링이 캡슐 안에 또 그려지지 않게 입력칸의 것만 끈다(`QuickAddField`와 같다).
          .focusEffectDisabled()
        #endif
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hitTarget, alignment: .leading)
      Button(action: submit) {
        Image(systemName: "arrow.up")
          // 원 안에 들어가야 하므로 글자 크기 설정을 따르지 않는 고정 크기다.
          .font(.system(size: DesignTokens.Size.iconGlyph, weight: .medium))
          .foregroundStyle(isBlank ? DesignTokens.Palette.textMuted : DesignTokens.Palette.onBrand)
          .frame(width: DesignTokens.Size.controlCompact, height: DesignTokens.Size.controlCompact)
          .background(isBlank ? DesignTokens.Palette.line : DesignTokens.Palette.brand, in: Circle())
          .frame(width: DesignTokens.Size.hitTarget, height: DesignTokens.Size.hitTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(isBlank)
      .accessibilityLabel(AppAction.add.accessibilityLabel)
    }
    // 입력 캡슐(`QuickAddField`)과 같다: 왼쪽 16, 터치 영역 안의 원이 가장자리에서 같은 간격(터치 6, 맥 8).
    .padding(.leading, DesignTokens.Space.md)
    .padding(.trailing, DesignTokens.Density.current.quickAddTrailingInset)
    .frame(minHeight: DesignTokens.Size.inputBar)
    .background(DesignTokens.Palette.raised, in: Capsule())
    #if os(macOS)
      .overlay {
        if isFocused {
          Capsule().strokeBorder(DesignTokens.Palette.brandBright, lineWidth: QuickAddField<EmptyView>.focusBorderWidth)
            .allowsHitTesting(false)
        }
      }
    #endif
  }

  // MARK: - 카테고리 칩

  private var categoryChips: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: DesignTokens.Space.xs) {
        ForEach(AddCategory.options(from: model.categories)) { option in
          let isSelected = option.id == AddCategory.resolved(categoryId, in: model.categories)
          Button { categoryId = option.id } label: {
            CategoryChoiceChip(option: option, isSelected: isSelected)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("카테고리: \(option.name)")
          .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
      }
    }
    // 줄은 가장자리까지 스크롤되고, 처음과 끝에서만 16 들여 쓴다.
    .contentMargins(.horizontal, DesignTokens.Space.md, for: .scrollContent)
    .frame(height: chipRowHeight)
  }

  // MARK: - 동작

  /// 포커스를 줄 차례가 오고 화면이 활성이면 준다. 토큰이 올 때마다 한 번씩만 준다.
  private func focusIfPending() {
    guard focusPending, scenePhase == .active else { return }
    focusPending = false
    Task {
      try? await Task.sleep(for: Self.focusDelay)
      isFocused = true
    }
  }

  private func submit() {
    guard !isBlank, savingTask == nil else { return }
    Task {
      let saved = await saveDraft()
      // 닫는 규칙이면 저장에 성공하고 남은 글이 없을 때만 닫는다. 아니면(이어 적기, 저장하는 동안 더 적은 글, 실패) 열어 두고 포커스를 돌려준다.
      if QuickMemoPresentation.closesAfterSubmit(rule: closeRule, saved: saved, isBlankAfterSave: isBlank) {
        onClose()
      } else {
        isFocused = true
      }
    }
  }

  /// "완료"·닫기: 적던 글이 있으면 저장한 뒤 닫는다. 이미 저장 중이면 그 저장이 끝난 뒤에 닫는다.
  /// 저장에 실패하면(진행 중이던 것이든 새로 한 것이든) 글을 남긴 채 열어 두고 알림을 보인다.
  private func finish() {
    Task {
      if let pending = savingTask, !(await pending.value) { return }
      // 저장하는 동안 더 적은 글이 있으면 마저 저장한다(성공 뒤에도 바뀐 글은 지우지 않는다).
      if !isBlank, !(await saveDraft()) { return }
      onClose()
    }
  }

  /// 적은 글을 오늘 할 일로 넣고 성공하면 입력을 비운다. 빈 글이거나 이미 저장 중이면 아무것도 하지 않는다.
  private func saveDraft() async -> Bool {
    guard !isBlank, savingTask == nil else { return false }
    let task = Task { await performSave() }
    savingTask = task
    return await task.value
  }

  /// `saveDraft`가 저장하는 작업으로 건다. 끝나면(입력과 알림 정리까지) `savingTask`를 비운다.
  private func performSave() async -> Bool {
    defer { savingTask = nil }
    let saved = text
    // 지워진 카테고리를 고른 채로 두었으면 미분류로 넣는다(없는 id로 할 일을 만들지 않는다).
    let target = AddCategory.resolved(categoryId, in: model.categories)
    guard await model.addTodo(title: saved, categoryId: target) else {
      // 뷰모델의 오류 알림은 오늘 목록(`TodayBriefingList`)도 같은 값으로 띄운다(본문이 떠 있는 동안은 목록이 미룬다).
      // 이 본문의 알림으로 옮기고 뷰모델 쪽은 지워 닫힌 뒤에 같은 알림이 또 뜨지 않게 한다.
      saveError = model.errorMessage
      model.dismissError()
      return false
    }
    text = QuickMemoDraft.textAfterSuccessfulSave(saved: saved, current: text)
    return true
  }

  /// 본문이 사라질 때 적던 글이 남아 있으면 저장한다. 닫혀도 뷰모델은 남아 있어 저장은 끝까지 간다.
  /// 본문이 이미 없으니 실패하면 글은 잃고, 뷰모델의 오류를 그대로 두어 오늘 목록(`TodayBriefingList`)이 알림을 띄운다.
  private func saveDraftOnDisappear() {
    guard QuickMemoDraft.shouldSaveOnDisappear(text: text, isSaving: savingTask != nil) else { return }
    let title = text
    let target = AddCategory.resolved(categoryId, in: model.categories)
    Task { _ = await model.addTodo(title: title, categoryId: target) }
  }
}

/// 칩 하나(보이는 높이 32): 색 점과 이름. 고른 것은 `selectedFill` 면에 1 `brandBright` 테두리. 터치 영역은 부모가 늘린다(터치 44).
private struct CategoryChoiceChip: View {
  /// 보이는 칩의 높이.
  static let height: CGFloat = 32

  let option: AddCategory.Option
  let isSelected: Bool

  var body: some View {
    HStack(spacing: 6) {
      Circle()
        .fill(
          DesignTokens.categoryMarkColor(
            forHex: option.colorHex,
            on: isSelected ? DesignTokens.Palette.Hex.selectedFill : DesignTokens.Palette.Hex.raised)
        )
        .frame(width: 8, height: 8)
      Text(option.name)
        .font(DesignTokens.Typography.fixedOnMac(.footnote, size: 12))
        .foregroundStyle(isSelected ? DesignTokens.Palette.textPrimary : DesignTokens.Palette.textSecondary)
        .lineLimit(1)
    }
    .padding(.horizontal, DesignTokens.Space.sm)
    .frame(height: Self.height)
    .background(isSelected ? DesignTokens.Palette.selectedFill : DesignTokens.Palette.raised, in: Capsule())
    .overlay {
      if isSelected {
        Capsule().strokeBorder(DesignTokens.Palette.brandBright, lineWidth: 1)
      }
    }
    .frame(minHeight: DesignTokens.Size.hitTarget)
    .contentShape(Rectangle())
  }
}
