import SwiftUI
import ThinkTodoCore

/// 카테고리 목록: 누르면 고치고, 오른쪽 위 +로 새로 만들고, 밀어서 지운다.
struct CategoryListView: View {
  @Bindable var model: ManageViewModel

  #if os(macOS)
    /// 줄을 누르면 부른다. 맥은 모달이 목록과 편집 화면을 한 상태로 바꾸므로 시트를 따로 열지 않는다.
    var onEdit: (TodoCategory) -> Void = { _ in }
    /// 편집에서 돌아올 때 보이게 할 줄.
    var revealId: UUID?
  #else
    @State private var editing: TodoCategory?
  #endif
  @State private var pendingDelete: TodoCategory?

  /// 왼쪽 점 칸(44)과 그 뒤 간격만큼 안쪽에서 구분선을 시작한다(오늘 목록의 행과 같은 정렬).
  private static var hairlineInset: CGFloat { DesignTokens.Size.hitTarget + DesignTokens.Space.sm }

  var body: some View {
    List {
      ForEach(model.categories) { category in
        Button { open(category) } label: {
          row(category, isLast: category.id == model.categories.last?.id)
        }
        .buttonStyle(.plain)
        .listRowInsets(ManageListStyle.rowInsets)
        .listRowSeparator(.hidden)
        .listRowBackground(DesignTokens.Palette.canvas)
        // 지우기 전에 확인을 거치므로 `role: .destructive`를 주지 않는다(행이 확인 전에 사라지지 않게).
        .swipeActions(edge: .trailing) {
          Button { pendingDelete = category } label: {
            Image(systemName: AppAction.delete.symbolName)
          }
          .accessibilityLabel(AppAction.delete.accessibilityLabel)
          // 스와이프 버튼의 아이콘은 시스템이 흰색으로 그려 색을 못 바꾼다. 하루 목록과 같이 dangerSoft 바탕을 쓴다.
          .tint(DesignTokens.Palette.dangerSoft)
        }
        .contextMenu {
          Button(role: .destructive) { pendingDelete = category } label: {
            Label(AppAction.delete.title, systemImage: AppAction.delete.symbolName)
          }
        }
      }
      .onDelete { offsets in
        pendingDelete = offsets.first.map { model.categories[$0] }
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    #if os(macOS)
      .manageModalScroll(revealing: revealId)
    #endif
    .overlay {
      if model.categories.isEmpty {
        ManageEmptyState(title: "카테고리가 없어요", systemImage: "folder")
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    #if os(iOS)
      .navigationTitle("카테고리")
      .navigationBarTitleDisplayMode(.inline)
      .canvasNavigationBar()
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          IconButton(systemName: AppAction.add.symbolName, accessibilityLabel: "카테고리 추가") {
            editing = model.newCategoryDraft()
          }
        }
      }
    #endif
    .task { await model.load() }
    // 맥은 시트를 또 열지 않는다. 편집 화면은 모달이 이 목록 대신 보인다(`MacListEditModal`).
    #if os(iOS)
      .sheet(item: $editing) { category in
        NavigationStack { CategoryEditView(model: model, category: category) }
          .presentationBackground(DesignTokens.Palette.canvas)
          .presentationCornerRadius(DesignTokens.Radius.sheet)
      }
    #endif
    .confirmationDialog(
      "카테고리를 지울까요?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
      titleVisibility: .visible, presenting: pendingDelete
    ) { category in
      Button("\(category.name) 지우기", role: .destructive) { Task { await model.delete(category: category.id) } }
      #if os(macOS)
        // 맥은 대화상자의 취소 단추가 "Cancel"로 뜨므로 직접 둔다. iOS는 시스템이 두는 취소(iPad는 팝오버)를 그대로 쓴다.
        Button("취소", role: .cancel) {}
      #endif
    } message: { _ in
      Text("이 카테고리에 있던 할 일은 지워지지 않고 미분류로 남습니다.")
    }
    .manageErrorAlert(model)
  }

  /// 줄을 눌렀을 때: iOS는 편집 시트를 열고, 맥은 모달에 알린다.
  private func open(_ category: TodoCategory) {
    #if os(macOS)
      onEdit(category)
    #else
      editing = category
    #endif
  }

  /// 색 점 + 이름. 점은 canvas 위에 놓이므로 그 면 기준으로 색을 보정한다.
  private func row(_ category: TodoCategory, isLast: Bool) -> some View {
    ListRowFrame {
      Circle()
        .fill(DesignTokens.categoryMarkColor(forHex: category.color, on: DesignTokens.Palette.Hex.canvas))
        .frame(width: 14, height: 14)
        .frame(width: DesignTokens.Size.hitTarget)
        .accessibilityHidden(true)
    } content: {
      Text(category.name)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .lineLimit(2)
    }
    .contentShape(Rectangle())
    .overlay(alignment: .bottom) {
      if !isLast { Hairline(leadingInset: Self.hairlineInset) }
    }
  }
}
