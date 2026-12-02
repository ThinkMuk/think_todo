import SwiftUI
import ThinkTodoCore

/// 카테고리 이름과 색을 고친다. 시트 안에서 열리고, 저장하면 닫힌다.
/// 이름 길이와 색 형식은 코어가 검사하고, 거절하면 알림만 뜨고 시트는 열려 있다.
/// 맥은 시트가 아니라 카테고리 모달 안의 편집 화면이다: 머리(‹ 카테고리 · 제목 · 저장)가 이 화면에 있고, 저장하거나 뒤로 가면 `onClose`가 목록으로 돌려보낸다.
struct CategoryEditView: View {
  let model: ManageViewModel
  /// 시트를 열 때 받은 값. 저장은 여기서 사용자가 바꾼 칸만 반영한다(그 사이 동기화로 들어온 다른 기기의 변경을 되돌리지 않게).
  let original: TodoCategory
  @State private var draft: TodoCategory
  /// 열 때 이미 있던 카테고리인가. 열 때 한 번만 정한다(`init`은 부모가 다시 그릴 때마다 불리지만 `State`의 처음 값만 쓰인다).
  /// 열린 뒤 다른 기기가 지워도 새로 만들기로 바뀌어 지워진 것을 되살리지 않게 한다.
  @State private var existedWhenOpened: Bool
  #if os(macOS)
    /// 저장했거나 뒤로 갈 때 목록으로 돌아간다(맥 모달이 정한다).
    let onClose: () -> Void
    @FocusState private var nameFocused: Bool
    /// 저장이 끝나기 전에 return과 저장 단추가 겹쳐 눌려도 한 번만 저장한다.
    @State private var isSaving = false
  #else
    @Environment(\.dismiss) private var dismiss
  #endif

  init(model: ManageViewModel, category: TodoCategory, onClose: @escaping () -> Void = {}) {
    self.model = model
    original = category
    _draft = State(initialValue: category)
    _existedWhenOpened = State(initialValue: model.categories.contains { $0.id == category.id })
    #if os(macOS)
      self.onClose = onClose
    #endif
  }

  private var isNew: Bool { !model.categories.contains { $0.id == draft.id } }

  #if os(macOS)
    var body: some View {
      VStack(spacing: 0) {
        MacEditHeader(
          modal: .categories, isNew: !existedWhenOpened, canSave: ManageEditRules.canSave(text: draft.name),
          onBack: onClose, onSave: saveAndClose)
        Hairline()
        ScrollView {
          VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
            card
            // 새 항목에는 지울 것이 없다. 지운 뒤에는 목록으로 돌아간다(코어가 거절해 아직 있으면 알림만 뜨고 남는다).
            if existedWhenOpened {
              MacDeleteButton(
                dialogTitle: "카테고리를 지울까요?", confirmTitle: "\(original.name) 지우기",
                message: "이 카테고리에 있던 할 일은 지워지지 않고 미분류로 남습니다.", onDelete: deleteAndClose)
            }
          }
          .padding(.horizontal, MacModal.sideInset)
          .padding(.top, DesignTokens.Space.md)
          .padding(.bottom, MacModal.sideInset)
        }
      }
      .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
      .task {
        // 들어올 때 이름 칸에 포커스를 준다. 새 항목은 빈 칸이고, 기존 항목은 커서가 글 끝에 있다.
        // 기다리는 사이 화면이 닫혔으면(취소) 아무것도 하지 않는다. 이 화면에는 이름 말고 글 칸이 없다.
        try? await Task.sleep(for: MacEditFocus.delay)
        guard !Task.isCancelled else { return }
        nameFocused = true
        if MacEditFocus.placesCaretAtEnd(isNew: !existedWhenOpened) {
          await Task.yield()
          guard !Task.isCancelled else { return }
          MacEditFocus.moveCaretToEnd()
        }
      }
      .manageErrorAlert(model)
    }

    /// 저장하고 목록으로 돌아간다. 코어가 거절하면 알림만 뜨고 이 화면에 남는다.
    private func saveAndClose() {
      guard !isSaving, ManageEditRules.canSave(text: draft.name) else { return }
      isSaving = true
      Task {
        let saved = await model.save(category: draft, editing: existedWhenOpened ? original : nil)
        isSaving = false
        if saved { onClose() }
      }
    }

    /// 확인을 거친 뒤에 지우고 목록으로 돌아간다.
    private func deleteAndClose() {
      Task {
        await model.delete(category: original.id)
        if !model.categories.contains(where: { $0.id == original.id }) { onClose() }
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
      .navigationTitle(isNew ? "새 카테고리" : "카테고리")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("취소") { dismiss() }
            .toolbarTextButton(.regular)
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("저장") {
            Task { if await model.save(category: draft, editing: existedWhenOpened ? original : nil) { dismiss() } }
          }
          .toolbarTextButton(.primary)
        }
      }
      .manageErrorAlert(model)
    }
  #endif

  private var card: some View {
    SurfaceCard {
      VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
        nameField
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          FormCaption("색")
          colorChoices
        }
      }
    }
  }

  @ViewBuilder
  private var nameField: some View {
    #if os(macOS)
      // return은 이 칸에서만 저장이다(저장 단추의 기본 단추 키와 같은 일이라 `isSaving`이 겹침을 막는다).
      UnderlineField("이름", text: $draft.name, focus: $nameFocused)
        .onSubmit(saveAndClose)
    #else
      UnderlineField("이름", text: $draft.name)
    #endif
  }

  /// 여섯 색. 칸마다 `hitTarget` 터치 영역(터치 44, 맥 32)에 색 원(`swatch`: 터치 28, 맥 20)을 놓고,
  /// 고른 색은 바깥 고리(`controlCompact`)와 체크로 보인다(색만으로 구분하지 않는다).
  private var colorChoices: some View {
    HStack(spacing: 0) {
      ForEach(DesignTokens.categoryPalette) { choice in
        let isSelected = draft.color == choice.hex
        Button { draft.color = choice.hex } label: {
          Circle()
            // 카드는 surface 면이라 그 면 기준으로 색을 보정한다(목록의 점과 같은 색으로 보이게).
            .fill(DesignTokens.categoryMarkColor(forHex: choice.hex, on: DesignTokens.Palette.Hex.surface))
            .frame(width: DesignTokens.Density.current.swatch, height: DesignTokens.Density.current.swatch)
            .overlay {
              if isSelected {
                Image(systemName: "checkmark")
                  .font(.system(size: DesignTokens.Density.current.swatchGlyph, weight: .bold))
                  .foregroundStyle(DesignTokens.Palette.canvas)
              }
            }
            .overlay {
              if isSelected {
                Circle()
                  .stroke(DesignTokens.Palette.textPrimary, lineWidth: 2)
                  .frame(width: DesignTokens.Size.controlCompact, height: DesignTokens.Size.controlCompact)
              }
            }
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
  }
}
