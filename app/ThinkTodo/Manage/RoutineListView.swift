import SwiftUI
import ThinkTodoCore

/// 루틴 목록: 누르면 고치고, 오른쪽 위 +로 새로 만들고, 밀어서 지운다. 꺼 둔 루틴도 여기서는 보인다.
struct RoutineListView: View {
  @Bindable var model: ManageViewModel

  #if os(macOS)
    /// 줄을 누르면 부른다. 맥은 모달이 목록과 편집 화면을 한 상태로 바꾸므로 시트를 따로 열지 않는다.
    var onEdit: (Routine) -> Void = { _ in }
    /// 편집에서 돌아올 때 보이게 할 줄.
    var revealId: UUID?
  #else
    @State private var editing: Routine?
  #endif

  /// 월=1 … 일=7(ISO-8601)의 한 글자 이름.
  static let weekdayNames = ["월", "화", "수", "목", "금", "토", "일"]

  /// 왼쪽 점 칸(44)과 그 뒤 간격만큼 안쪽에서 구분선을 시작한다(카테고리 목록과 같은 정렬).
  private static var hairlineInset: CGFloat { DesignTokens.Size.hitTarget + DesignTokens.Space.sm }

  var body: some View {
    List {
      ForEach(model.routines) { routine in
        Button { open(routine) } label: {
          row(routine, isLast: routine.id == model.routines.last?.id)
        }
        .buttonStyle(.plain)
        .listRowInsets(ManageListStyle.rowInsets)
        .listRowSeparator(.hidden)
        .listRowBackground(DesignTokens.Palette.canvas)
        .swipeActions(edge: .trailing) {
          Button(role: .destructive) { Task { await model.delete(routine: routine.id) } } label: {
            Image(systemName: AppAction.delete.symbolName)
          }
          .accessibilityLabel(AppAction.delete.accessibilityLabel)
          // 스와이프 버튼의 아이콘은 시스템이 흰색으로 그려 색을 못 바꾼다. 하루 목록과 같이 dangerSoft 바탕을 쓴다.
          .tint(DesignTokens.Palette.dangerSoft)
        }
        .contextMenu {
          Button(role: .destructive) { Task { await model.delete(routine: routine.id) } } label: {
            Label(AppAction.delete.title, systemImage: AppAction.delete.symbolName)
          }
        }
      }
      .onDelete { offsets in
        let ids = offsets.map { model.routines[$0].id }
        Task { for id in ids { await model.delete(routine: id) } }
      }
    }
    .listStyle(.plain)
    .scrollContentBackground(.hidden)
    #if os(macOS)
      .manageModalScroll(revealing: revealId)
    #endif
    .overlay {
      if model.routines.isEmpty {
        ManageEmptyState(title: "루틴이 없어요", systemImage: "repeat")
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    #if os(iOS)
      .navigationTitle("루틴")
      .navigationBarTitleDisplayMode(.inline)
      .canvasNavigationBar()
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          IconButton(systemName: AppAction.add.symbolName, accessibilityLabel: "루틴 추가") {
            editing = model.newRoutineDraft()
          }
        }
      }
    #endif
    .task { await model.load() }
    // 맥은 시트를 또 열지 않는다. 편집 화면은 모달이 이 목록 대신 보인다(`MacListEditModal`).
    #if os(iOS)
      .sheet(item: $editing) { routine in
        NavigationStack { RoutineEditView(model: model, routine: routine) }
          .presentationBackground(DesignTokens.Palette.canvas)
          .presentationCornerRadius(DesignTokens.Radius.sheet)
      }
    #endif
    .manageErrorAlert(model)
  }

  /// 줄을 눌렀을 때: iOS는 편집 시트를 열고, 맥은 모달에 알린다.
  private func open(_ routine: Routine) {
    #if os(macOS)
      onEdit(routine)
    #else
      editing = routine
    #endif
  }

  /// 카테고리 색 점 + 제목 + 요약. 카테고리가 없거나 목록에 없으면 점은 미분류 색이다. 꺼 둔 루틴은 제목이 흐리다.
  private func row(_ routine: Routine, isLast: Bool) -> some View {
    let colorHex = model.categories.first { $0.id == routine.categoryId }?.color
    return ListRowFrame {
      Circle()
        .fill(DesignTokens.categoryMarkColor(forHex: colorHex, on: DesignTokens.Palette.Hex.canvas))
        .frame(width: 14, height: 14)
        .frame(width: DesignTokens.Size.hitTarget)
        .accessibilityHidden(true)
    } content: {
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        Text(routine.title)
          .font(DesignTokens.Typography.body)
          .foregroundStyle(routine.isActive ? DesignTokens.Palette.textPrimary : DesignTokens.Palette.textSecondary)
          .lineLimit(2)
        Text(summary(of: routine))
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
      }
    }
    .contentShape(Rectangle())
    .overlay(alignment: .bottom) {
      if !isLast { Hairline(leadingInset: Self.hairlineInset) }
    }
  }

  /// "매일", "월 수 금" 같은 한 줄 요약(꺼 둔 것은 "꺼짐"이 붙는다).
  private func summary(of routine: Routine) -> String {
    let days =
      routine.weekdays.count == 7
      ? "매일"
      : routine.weekdays.compactMap { Self.weekdayNames.indices.contains($0 - 1) ? Self.weekdayNames[$0 - 1] : nil }
        .joined(separator: " ")
    return routine.isActive ? days : "\(days) · 꺼짐"
  }
}
