import SwiftUI
import ThinkTodoCore

/// 루틴 목록: 누르면 고치고, 오른쪽 위 +로 새로 만들고, 밀어서 지운다. 꺼 둔 루틴도 여기서는 보인다.
struct RoutineListView: View {
  @Bindable var model: ManageViewModel

  @State private var editing: Routine?

  /// 월=1 … 일=7(ISO-8601)의 한 글자 이름.
  static let weekdayNames = ["월", "화", "수", "목", "금", "토", "일"]

  var body: some View {
    List {
      ForEach(model.routines) { routine in
        Button { editing = routine } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(routine.title)
              .foregroundStyle(routine.isActive ? Color.primary : Color.secondary)
            Text(summary(of: routine))
              .font(.caption)
              .foregroundStyle(.secondary)
          }
        }
        .contextMenu {
          Button("삭제", role: .destructive) { Task { await model.delete(routine: routine.id) } }
        }
        .listRowBackground(DesignTokens.Palette.canvas)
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
        ContentUnavailableView("루틴 없음", systemImage: "repeat")
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    .navigationTitle("루틴")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Button { editing = model.newRoutineDraft() } label: { Image(systemName: "plus") }
          .accessibilityLabel("루틴 추가")
      }
    }
    .task { await model.load() }
    .sheet(item: $editing) { routine in
      NavigationStack { RoutineEditView(model: model, routine: routine) }
    }
    .manageErrorAlert(model)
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
