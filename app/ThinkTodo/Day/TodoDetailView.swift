import SwiftUI
import ThinkTodoCore

/// 할 일 상세: 제목, 카테고리, 아래쪽 메모. 따로 저장 버튼을 두지 않고 화면을 떠나거나 앱이 비활성이 될 때 저장한다.
///
/// 저장은 사용자가 바꾼 필드(`baseline`과 다른 것)만 저장소의 현재 기록에 반영한다. 화면을 여는 사이 낡아 버린 사본으로
/// 기록 전체를 덮어쓰면 다른 기기의 변경(완료, 날짜)을 되돌리기 때문이다.
struct TodoDetailView: View {
  let model: DayViewModel
  let todo: Todo
  /// 화면을 닫는다. 어떻게 닫을지(스택에서 빼기, 칸 접기)는 쓰는 쪽이 정한다.
  let onClose: () -> Void

  /// 화면이 열렸을 때(또는 마지막으로 저장했을 때) 사용자가 본 값. 이것과 입력값의 차이가 사용자가 바꾼 것이다.
  @State private var baseline: Todo
  @State private var title: String
  @State private var memo: String
  @State private var categoryId: UUID?
  @Environment(\.scenePhase) private var scenePhase

  init(model: DayViewModel, todo: Todo, onClose: @escaping () -> Void) {
    self.model = model
    self.todo = todo
    self.onClose = onClose
    _baseline = State(initialValue: todo)
    _title = State(initialValue: todo.title)
    _memo = State(initialValue: todo.memo ?? "")
    _categoryId = State(initialValue: todo.categoryId)
  }

  var body: some View {
    content
      .onDisappear { Task { await save() } }
      .onChange(of: scenePhase) { _, phase in
        if phase != .active { Task { await save() } }
      }
  }

  /// iOS는 내비게이션 바에 제목과 미루기 메뉴를 둔다. 맥은 오른쪽 칸 안이라 바가 없어, 미루기 메뉴와 닫기 버튼을 내용 위쪽에 둔다.
  @ViewBuilder
  private var content: some View {
    #if os(macOS)
      VStack(spacing: 0) {
        HStack {
          PostponeMenu(date: todo.date) { target in Task { await postpone(to: target) } }
          Spacer()
          Button(action: onClose) { Image(systemName: "xmark") }
            .buttonStyle(.borderless)
            .accessibilityLabel("닫기")
        }
        .padding(.horizontal, DesignTokens.Spacing.medium)
        .padding(.vertical, DesignTokens.Spacing.small)
        form
      }
      .background { DesignTokens.background.ignoresSafeArea() }
    #else
      form
        .navigationTitle("상세")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .primaryAction) {
            PostponeMenu(date: todo.date) { target in Task { await postpone(to: target) } }
          }
        }
    #endif
  }

  private var form: some View {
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
  }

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

  private func save() async {
    let base = baseline
    var edited = base
    edited.title = title
    edited.memo = memo
    edited.categoryId = categoryId
    if await model.save(from: base, to: edited) {
      baseline = edited
      return
    }
    guard edited.title != base.title else { return }
    // 제목이 거절돼도(알림은 이미 떴다) 메모와 카테고리는 잃지 않게 원래 제목으로 다시 저장한다.
    edited.title = base.title
    if await model.save(from: base, to: edited) { baseline = edited }
  }
}
