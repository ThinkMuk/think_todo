import SwiftUI
import ThinkTodoCore

/// 카테고리 목록: 누르면 고치고, 오른쪽 위 +로 새로 만들고, 밀어서 지운다.
struct CategoryListView: View {
  @Bindable var model: ManageViewModel

  @State private var editing: TodoCategory?
  @State private var pendingDelete: TodoCategory?

  var body: some View {
    List {
      ForEach(model.categories) { category in
        Button { editing = category } label: {
          HStack(spacing: DesignTokens.Space.xs) {
            Circle()
              .fill(DesignTokens.categoryMarkColor(forHex: category.color))
              .frame(width: 14, height: 14)
            Text(category.name)
              .foregroundStyle(Color.primary)
          }
        }
        .contextMenu {
          Button("삭제", role: .destructive) { pendingDelete = category }
        }
        .listRowBackground(DesignTokens.Palette.canvas)
      }
      .onDelete { offsets in
        pendingDelete = offsets.first.map { model.categories[$0] }
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    .overlay {
      if model.categories.isEmpty {
        ContentUnavailableView("카테고리 없음", systemImage: "folder")
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    .navigationTitle("카테고리")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button { editing = model.newCategoryDraft() } label: { Image(systemName: "plus") }
          .accessibilityLabel("카테고리 추가")
      }
    }
    .task { await model.load() }
    .sheet(item: $editing) { category in
      NavigationStack { CategoryEditView(model: model, category: category) }
    }
    .confirmationDialog(
      "카테고리를 지울까요?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
      titleVisibility: .visible, presenting: pendingDelete
    ) { category in
      Button("\(category.name) 지우기", role: .destructive) { Task { await model.delete(category: category.id) } }
    } message: { _ in
      Text("이 카테고리의 할 일은 지워지지 않고 미분류로 보입니다.")
    }
    .manageErrorAlert(model)
  }
}
