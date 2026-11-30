import SwiftUI
import ThinkTodoCore

/// 카테고리 이름과 색을 고친다. 시트 안에서 열리고, 저장하면 닫힌다.
/// 이름 길이와 색 형식은 코어가 검사하고, 거절하면 알림만 뜨고 시트는 열려 있다.
struct CategoryEditView: View {
  let model: ManageViewModel
  @State private var draft: TodoCategory
  @Environment(\.dismiss) private var dismiss

  init(model: ManageViewModel, category: TodoCategory) {
    self.model = model
    _draft = State(initialValue: category)
  }

  private var isNew: Bool { !model.categories.contains { $0.id == draft.id } }

  var body: some View {
    Form {
      Section("이름") {
        TextField("이름", text: $draft.name)
      }
      Section("색") {
        HStack(spacing: DesignTokens.Spacing.medium) {
          ForEach(DesignTokens.categoryPalette) { choice in
            Button { draft.color = choice.hex } label: {
              Circle()
                .fill(choice.color)
                .frame(width: 28, height: 28)
                .overlay {
                  if draft.color == choice.hex {
                    Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(DesignTokens.background)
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
    .background { DesignTokens.background.ignoresSafeArea() }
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
          Task { if await model.save(category: draft) { dismiss() } }
        }
      }
    }
    .manageErrorAlert(model)
  }
}
