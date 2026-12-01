#if os(iOS)
  import SwiftUI
  import ThinkTodoCore

  /// 잠금화면·홈 화면 위젯의 `thinktodo://add`가 여는 빠른 메모 시트. 열리면 바로 키보드가 올라와 오늘 할 일을 한 줄씩 적는다.
  /// 위에 제목 "빠른 메모"와 글자 버튼 "완료"(닫기), 그 아래 입력 캡슐(오른쪽 36 보내기 버튼), 카테고리 칩 줄, 안내 한 줄이다.
  /// return이나 보내기로 오늘 날짜와 고른 카테고리로 추가하고, 입력을 비우되 포커스는 그대로 둔다(이어서 적는다).
  /// 추가는 오늘 탭과 같은 뷰모델의 `addTodo`를 거친다. 오늘 탭의 입력창은 이 시트가 열린 동안 포커스를 받지 않는다(`TodayScreen`).
  struct QuickMemoSheet: View {
    /// 오늘 탭의 뷰모델. 오늘 날짜의 할 일이 들어가고, 카테고리 칩 목록도 여기서 읽는다.
    let model: DayViewModel

    /// 요청을 받은 뒤 포커스를 주기까지 기다리는 시간. 시트가 자리 잡은 뒤여야 키보드가 붙는다(`AddTodoField`와 같다).
    private static let focusDelay: Duration = .milliseconds(350)
    /// 높이를 재기 전에 쓰는 값. 안쪽 내용이 정해지면 잰 값으로 바뀐다.
    private static let fallbackHeight: CGFloat = 224

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    /// 딥링크의 "입력에 포커스" 요청. 이 시트가 받고 끈다(이미 열려 있을 때 또 와도 다시 포커스를 준다).
    @Environment(\.addFocusRequest) private var focusRequest

    @State private var text = ""
    /// 고른 카테고리(nil이면 미분류). 시트가 열려 있는 동안 남아 이어서 같은 곳에 적는다.
    @State private var categoryId: UUID?
    @State private var contentHeight = QuickMemoSheet.fallbackHeight
    @FocusState private var isFocused: Bool

    private var isBlank: Bool {
      text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
        Text("오늘 할 일에 바로 들어가요. 이어서 계속 적을 수 있어요.")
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
      .onChange(of: focusRequest.wrappedValue, initial: true) { _, _ in focusIfRequested() }
      // 잠금화면에서 열리면 요청이 먼저 오고 화면은 나중에 활성이 된다. 활성이 된 뒤에 포커스를 준다.
      .onChange(of: scenePhase) { _, _ in focusIfRequested() }
      .alert(
        "문제가 생겼어요",
        isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
      ) {
        Button("확인", role: .cancel) {}
      } message: {
        Text(model.errorMessage ?? "")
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
        Button("완료") { dismiss() }
          .font(.system(.subheadline))
          .foregroundStyle(DesignTokens.Palette.brandBright)
          .padding(.horizontal, DesignTokens.Space.xxs)
          .frame(minHeight: DesignTokens.Size.hitTarget)
          .contentShape(Rectangle())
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

    private func focusIfRequested() {
      guard focusRequest.wrappedValue, scenePhase == .active else { return }
      focusRequest.wrappedValue = false
      Task {
        try? await Task.sleep(for: Self.focusDelay)
        isFocused = true
      }
    }

    private func submit() {
      guard !isBlank else { return }
      let title = text
      // 지워진 카테고리를 고른 채로 두었으면 미분류로 넣는다(없는 id로 할 일을 만들지 않는다).
      let target = AddCategory.resolved(categoryId, in: model.categories)
      Task {
        if await model.addTodo(title: title, categoryId: target) { text = "" }
        // 이어서 바로 다음 할 일을 적을 수 있게 한다.
        isFocused = true
      }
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
