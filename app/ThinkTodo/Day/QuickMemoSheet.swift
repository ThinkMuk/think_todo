#if os(iOS)
  import SwiftUI
  import ThinkTodoCore

  /// 잠금화면·홈 화면 위젯의 `thinktodo://add`가 여는 빠른 메모 시트. 열리면 바로 키보드가 올라와 오늘 할 일 하나를 적는다.
  /// 위에 제목 "빠른 메모"와 글자 버튼 "완료"(적던 글이 있으면 저장하고 닫는다), 그 아래 입력 캡슐(오른쪽 36 보내기 버튼), 카테고리 칩 줄, 안내 한 줄이다.
  /// return이나 보내기로 오늘 날짜와 고른 카테고리로 추가하고, 성공하면 시트를 닫는다(한 번에 하나만 적는다). 실패하면 글을 남긴 채 열어 둔다.
  /// 적던 글이 있으면 아래로 끌어 닫을 수 없고 "완료"로만 닫는다(저장에 실패하면 열어 둔 채 글을 남긴다). 판단은 `QuickMemoDraft`다.
  /// 추가는 오늘 탭과 같은 뷰모델의 `addTodo`를 거친다. 오늘 탭의 입력창은 이 시트가 열린 동안 포커스를 받지 않는다(`TodayScreen`).
  struct QuickMemoSheet: View {
    /// 오늘 탭의 뷰모델. 오늘 날짜의 할 일이 들어가고, 카테고리 칩 목록도 여기서 읽는다.
    let model: DayViewModel
    /// 딥링크가 올 때마다 바뀌는 값(`PhoneRoot`가 올린다). 바뀌면 입력에 포커스를 준다. 이미 열려 있을 때 또 와도 다시 포커스를 받는다.
    let focusToken: Int

    /// 요청을 받은 뒤 포커스를 주기까지 기다리는 시간. 시트가 자리 잡은 뒤여야 키보드가 붙는다(`AddTodoField`와 같다).
    private static let focusDelay: Duration = .milliseconds(350)
    /// 높이를 재기 전에 쓰는 값. 안쪽 내용이 정해지면 잰 값으로 바뀐다.
    private static let fallbackHeight: CGFloat = 224

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var text = ""
    /// 고른 카테고리(nil이면 미분류).
    @State private var categoryId: UUID?
    @State private var contentHeight = QuickMemoSheet.fallbackHeight
    /// 저장하는 중인 작업. 있는 동안 보내기와 "완료"가 같은 글을 두 번 넣지 않는다. 저장 중에 "완료"를 누르면 이 작업이 끝나길 기다린다.
    @State private var savingTask: Task<Bool, Never>?
    /// 이 시트에서 낸 저장이 실패했을 때의 알림 문구. 뷰모델의 오류는 여기로 옮기고 지워, 오늘 목록의 알림과 겹치지 않게 한다.
    @State private var saveError: String?
    /// 포커스를 주어야 하는데 아직 못 준 상태. 잠금화면에서 열리면 토큰이 먼저 오고 화면은 나중에 활성이 되므로, 활성이 될 때까지 들고 있는다.
    @State private var focusPending = false
    @FocusState private var isFocused: Bool

    private var isBlank: Bool {
      QuickMemoDraft.isBlank(text)
    }

    var body: some View {
      VStack(alignment: .leading, spacing: 0) {
        header
        inputCapsule
          .padding(.horizontal, DesignTokens.Space.md)
          .padding(.top, DesignTokens.Space.md)
        // 칩의 터치 영역은 44(보이는 칩은 32)라, 위아래 간격을 6씩 줄여 눈에 보이는 간격이 16이 되게 한다.
        categoryChips
          .padding(.top, 10)
        Text("오늘 할 일에 바로 들어가요.")
          .font(.system(.caption))
          .foregroundStyle(DesignTokens.Palette.textMuted)
          .padding(.horizontal, DesignTokens.Space.md)
          .padding(.top, 10)
          .padding(.bottom, DesignTokens.Space.md)
      }
      .padding(.top, DesignTokens.Space.lg)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .top)
      .background {
        GeometryReader { proxy in
          Color.clear.preference(key: ContentHeightKey.self, value: proxy.size.height)
        }
      }
      .onPreferenceChange(ContentHeightKey.self) { if $0 > 0 { contentHeight = $0 } }
      .frame(maxHeight: .infinity, alignment: .top)
      .presentationDetents([.height(contentHeight)])
      .presentationBackground(DesignTokens.Palette.surface)
      .presentationCornerRadius(DesignTokens.Radius.sheet)
      .presentationDragIndicator(.hidden)
      .onChange(of: focusToken, initial: true) { _, _ in
        focusPending = true
        focusIfPending()
      }
      // 잠금화면에서 열리면 토큰이 먼저 오고 화면은 나중에 활성이 된다. 활성이 된 뒤에 포커스를 준다.
      .onChange(of: scenePhase) { _, _ in focusIfPending() }
      // 적던 글이 있으면 끌어 닫지 못하게 해 "완료"(저장)로만 닫게 한다. 저장에 실패해도 글을 잃지 않는다.
      .interactiveDismissDisabled(QuickMemoDraft.blocksInteractiveDismiss(text: text, isSaving: savingTask != nil))
      // 위 막음을 지나 시트가 사라지는 경우(코드로 내려질 때)를 위한 안전장치다. "완료"와 보내기(return)는 저장 뒤 입력을 비우고 닫아 여기서는 빈 글이다.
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
          .font(.system(.body, weight: .medium))
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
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
      .padding(.horizontal, DesignTokens.Space.md)
    }

    // MARK: - 입력

    private var inputCapsule: some View {
      HStack(spacing: 10) {
        TextField("할 일 추가", text: $text, prompt: Text("할 일 추가").foregroundStyle(DesignTokens.Palette.textMuted))
          .textFieldStyle(.plain)
          .font(.system(.callout))
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .tint(DesignTokens.Palette.brandBright)
          .submitLabel(.done)
          .onSubmit(submit)
          .focused($isFocused)
          .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hitTarget, alignment: .leading)
        Button(action: submit) {
          Image(systemName: "arrow.up")
            // 36 원 안에 들어가야 하므로 글자 크기 설정을 따르지 않는 고정 크기다.
            .font(.system(size: 16, weight: .medium))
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
      // 입력 캡슐(`QuickAddField`)과 같다: 왼쪽 16, 44 터치 영역 안의 36 원이 가장자리에서 6.
      .padding(.leading, DesignTokens.Space.md)
      .padding(.trailing, 2)
      .frame(minHeight: DesignTokens.Size.inputBar)
      .background(DesignTokens.Palette.raised, in: Capsule())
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
      // 줄은 시트 가장자리까지 스크롤되고, 처음과 끝에서만 16 들여 쓴다.
      .contentMargins(.horizontal, DesignTokens.Space.md, for: .scrollContent)
      .frame(height: DesignTokens.Size.hitTarget)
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
        // 추가에 성공하면 닫는다. 저장하는 동안 더 적은 글이 남았거나 실패했으면 열어 두고 포커스를 돌려준다.
        if await saveDraft(), isBlank {
          dismiss()
        } else {
          isFocused = true
        }
      }
    }

    /// "완료": 적던 글이 있으면 저장한 뒤 닫는다. 이미 저장 중이면 그 저장이 끝난 뒤에 닫는다.
    /// 저장에 실패하면(진행 중이던 것이든 새로 한 것이든) 글을 남긴 채 열어 두고 알림을 보인다.
    private func finish() {
      Task {
        if let pending = savingTask, !(await pending.value) { return }
        // 저장하는 동안 더 적은 글이 있으면 마저 저장한다(성공 뒤에도 바뀐 글은 지우지 않는다).
        if !isBlank, !(await saveDraft()) { return }
        dismiss()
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
        // 뷰모델의 오류 알림은 오늘 목록(`DayListView`)도 같은 값으로 띄운다(시트가 떠 있는 동안은 목록이 미룬다).
        // 이 시트의 알림으로 옮기고 뷰모델 쪽은 지워 시트가 닫힌 뒤에 같은 알림이 또 뜨지 않게 한다.
        saveError = model.errorMessage
        model.dismissError()
        return false
      }
      text = QuickMemoDraft.textAfterSuccessfulSave(saved: saved, current: text)
      return true
    }

    /// 시트가 사라질 때 적던 글이 남아 있으면 저장한다. 시트가 닫혀도 뷰모델은 남아 있어 저장은 끝까지 간다.
    /// 시트가 이미 없으니 실패하면 글은 잃고, 뷰모델의 오류를 그대로 두어 오늘 목록(`DayListView`)이 알림을 띄운다.
    private func saveDraftOnDisappear() {
      guard QuickMemoDraft.shouldSaveOnDisappear(text: text, isSaving: savingTask != nil) else { return }
      let title = text
      let target = AddCategory.resolved(categoryId, in: model.categories)
      Task { _ = await model.addTodo(title: title, categoryId: target) }
    }
  }

  /// 칩 하나(보이는 높이 32): 색 점과 이름. 고른 것은 `selectedFill` 면에 1 `brandBright` 테두리. 터치 영역은 부모가 44로 늘린다.
  private struct CategoryChoiceChip: View {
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
          .font(.system(.footnote))
          .foregroundStyle(isSelected ? DesignTokens.Palette.textPrimary : DesignTokens.Palette.textSecondary)
          .lineLimit(1)
      }
      .padding(.horizontal, DesignTokens.Space.sm)
      .frame(height: 32)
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

  /// 시트 안쪽 내용의 높이. 이 높이에 맞춰 시트 높이(`presentationDetents`)를 정한다.
  private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
      value = max(value, nextValue())
    }
  }
#endif
