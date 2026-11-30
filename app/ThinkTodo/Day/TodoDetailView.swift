import SwiftUI
import ThinkTodoCore

/// 할 일 상세: 제목, 카테고리, 아래쪽 메모. 따로 저장 버튼을 두지 않고 화면을 떠나거나 앱이 비활성이 될 때 저장한다.
struct TodoDetailView: View {
  let model: DayViewModel
  let todo: Todo

  @State private var title: String
  @State private var memo: String
  @State private var categoryId: UUID?
  @Environment(\.scenePhase) private var scenePhase

  init(model: DayViewModel, todo: Todo) {
    self.model = model
    self.todo = todo
    _title = State(initialValue: todo.title)
    _memo = State(initialValue: todo.memo ?? "")
    _categoryId = State(initialValue: todo.categoryId)
  }

  var body: some View {
    Form {
      Section("제목") {
        TextField("제목", text: $title)
      }
      Section("카테고리") {
        Picker("카테고리", selection: categorySelection) {
          Text("미분류").tag(UUID?.none)
          ForEach(categoryChoices) { category in
            Text(category.name).tag(UUID?.some(category.id))
          }
        }
      }
      Section("메모") {
        TextEditor(text: $memo)
          .frame(minHeight: 160)
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background { DesignTokens.background.ignoresSafeArea() }
    .navigationTitle("상세")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .onDisappear { Task { await save() } }
    .onChange(of: scenePhase) { _, phase in
      if phase != .active { Task { await save() } }
    }
  }

  /// 이 날의 카테고리들(코어에 카테고리 목록 조회가 없어 할 일이 있는 카테고리만 나온다).
  private var categoryChoices: [TodoCategory] { model.knownCategories }

  /// 저장된 카테고리가 목록에 없으면(삭제됨 등) 미분류로 보이되, 사용자가 바꾸기 전에는 저장된 값을 건드리지 않는다.
  private var categorySelection: Binding<UUID?> {
    Binding(
      get: { categoryChoices.contains { $0.id == categoryId } ? categoryId : nil },
      set: { categoryId = $0 })
  }

  private func save() async {
    var edited = model.todo(id: todo.id) ?? todo
    edited.title = title
    edited.memo = memo
    edited.categoryId = categoryId
    guard await model.save(edited) == false, edited.title != todo.title else { return }
    // 제목이 거절돼도(알림은 이미 떴다) 메모와 카테고리는 잃지 않게 원래 제목으로 다시 저장한다.
    edited.title = todo.title
    _ = await model.save(edited)
  }
}
