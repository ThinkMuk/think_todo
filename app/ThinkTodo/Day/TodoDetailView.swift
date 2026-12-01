import SwiftUI
import ThinkTodoCore

/// 할 일 상세: 카드 한 장에 제목, 카테고리, 메모, 그 아래 내일로·미루기·삭제. 따로 저장 버튼을 두지 않고 화면을 떠나거나 앱이 비활성이 될 때 저장한다.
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
  /// 삭제를 시작했는가. 켜져 있으면 저장하지 않는다(삭제 뒤 `onDisappear`가 도는 저장이 "이미 삭제된 할 일" 알림을 띄우지 않게).
  @State private var isDeleting = false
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
      .onDisappear(perform: saveInBackground)
      .onChange(of: scenePhase) { _, phase in
        if phase != .active { saveInBackground() }
      }
  }

  /// iOS는 내비게이션 바에 제목만 둔다. 맥은 오른쪽 칸 안이라 바가 없어, 내용 위쪽에 닫기 버튼을 둔다.
  /// 내일로·미루기·삭제는 두 플랫폼 모두 카드 아래 한 줄에 있다.
  @ViewBuilder
  private var content: some View {
    #if os(macOS)
      VStack(spacing: 0) {
        HStack {
          Spacer()
          IconButton(.close, perform: onClose)
        }
        .padding(.horizontal, DesignTokens.Space.xs)
        form
      }
      .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    #else
      form
        .navigationTitle("상세")
        .navigationBarTitleDisplayMode(.inline)
        .canvasNavigationBar()
    #endif
  }

  private var form: some View {
    ScrollView {
      VStack(spacing: DesignTokens.Space.md) {
        SurfaceCard {
          VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
            UnderlineField("제목", text: $title)
            CategoryPickerRow(categories: categoryChoices, selection: categorySelection)
            MemoField(text: $memo)
          }
        }
        HStack(spacing: DesignTokens.Space.xs) {
          PostponeMenu(date: todo.date) { target in Task { await postpone(to: target) } }
          Spacer(minLength: 0)
          IconButton(.delete, tone: .danger) { Task { await deleteTodo() } }
        }
      }
      .padding(DesignTokens.Space.md)
    }
    #if os(iOS)
      .scrollDismissesKeyboard(.interactively)
    #endif
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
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

  /// 지우고 화면을 닫는다. 저장을 건너뛰어야 하므로 `isDeleting`은 지우기를 기다리기 전에 켠다
  /// (지우기 안의 다시 읽기가 끝나는 순간 상위 화면이 이 뷰를 치워 `onDisappear`가 돈다).
  /// 지우지 못했으면(알림은 이미 떴다) 플래그를 되돌리고 화면을 그대로 둔다.
  private func deleteTodo() async {
    guard !isDeleting else { return }
    isDeleting = true
    await model.delete(todo.id)
    if model.todo(id: todo.id) != nil {
      isDeleting = false
      return
    }
    onClose()
  }

  /// 화면을 떠나거나 앱이 비활성이 될 때의 저장. 삭제 중이면 하지 않는다.
  private func saveInBackground() {
    guard !isDeleting else { return }
    Task { await save() }
  }

  private func save() async {
    guard !isDeleting else { return }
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
