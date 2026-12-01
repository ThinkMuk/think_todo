import SwiftUI
import ThinkTodoCore

/// 루틴 목록: 누르면 고치고, 오른쪽 위 +로 새로 만들고, 밀어서 지운다. 꺼 둔 루틴도 여기서는 보인다.
struct RoutineListView: View {
  @Bindable var model: ManageViewModel

  #if os(macOS)
    /// 올라갈 때마다 새 루틴 편집을 연다(맥 패널의 추가 버튼이 올린다).
    var addToken = 0
  #endif

  @State private var editing: Routine?

  /// 월=1 … 일=7(ISO-8601)의 한 글자 이름.
  static let weekdayNames = ["월", "화", "수", "목", "금", "토", "일"]

  /// 왼쪽 점 칸(44)과 그 뒤 간격만큼 안쪽에서 구분선을 시작한다(카테고리 목록과 같은 정렬).
  private static var hairlineInset: CGFloat { DesignTokens.Size.hitTarget + DesignTokens.Space.sm }

  var body: some View {
    List {
      ForEach(model.routines) { routine in
        Button { editing = routine } label: {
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
    #else
      // 맥은 제목과 추가 버튼을 창 툴바에 올리지 않는다(제목 막대가 생겨 위 막대가 밀린다). 패널의 `MacManagePane`가 버튼을 두고 이 값을 올린다.
      .onChange(of: addToken) { _, _ in editing = model.newRoutineDraft() }
    #endif
    .task { await model.load() }
    .sheet(item: $editing) { routine in
      NavigationStack { RoutineEditView(model: model, routine: routine) }
        .presentationBackground(DesignTokens.Palette.canvas)
        .presentationCornerRadius(DesignTokens.Radius.sheet)
    }
    .manageErrorAlert(model)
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
