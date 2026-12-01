import SwiftUI
import ThinkTodoCore

/// 카테고리 이름과 색을 고친다. 시트 안에서 열리고, 저장하면 닫힌다.
/// 이름 길이와 색 형식은 코어가 검사하고, 거절하면 알림만 뜨고 시트는 열려 있다.
struct CategoryEditView: View {
  let model: ManageViewModel
  /// 시트를 열 때 받은 값. 저장은 여기서 사용자가 바꾼 칸만 반영한다(그 사이 동기화로 들어온 다른 기기의 변경을 되돌리지 않게).
  let original: TodoCategory
  @State private var draft: TodoCategory
  /// 열 때 이미 있던 카테고리인가. 열 때 한 번만 정한다(`init`은 부모가 다시 그릴 때마다 불리지만 `State`의 처음 값만 쓰인다).
  /// 열린 뒤 다른 기기가 지워도 새로 만들기로 바뀌어 지워진 것을 되살리지 않게 한다.
  @State private var existedWhenOpened: Bool
  @Environment(\.dismiss) private var dismiss

  init(model: ManageViewModel, category: TodoCategory) {
    self.model = model
    original = category
    _draft = State(initialValue: category)
    _existedWhenOpened = State(initialValue: model.categories.contains { $0.id == category.id })
  }

  private var isNew: Bool { !model.categories.contains { $0.id == draft.id } }

  var body: some View {
    Form {
      Section("이름") {
        TextField("이름", text: $draft.name)
      }
      Section("색") {
        HStack(spacing: DesignTokens.Space.md) {
          ForEach(DesignTokens.categoryPalette) { choice in
            Button { draft.color = choice.hex } label: {
              Circle()
                .fill(choice.color)
                .frame(width: 28, height: 28)
                .overlay {
                  if draft.color == choice.hex {
                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(DesignTokens.Palette.canvas)
                  }
                }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(choice.name)
            .accessibilityAddTraits(draft.color == choice.hex ? .isSelected : [])
          }
        }
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    .navigationTitle(isNew ? "새 카테고리" : "카테고리")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("취소") { dismiss() }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("저장") {
          Task { if await model.save(category: draft, editing: existedWhenOpened ? original : nil) { dismiss() } }
        }
      }
    }
    .manageErrorAlert(model)
  }
}
