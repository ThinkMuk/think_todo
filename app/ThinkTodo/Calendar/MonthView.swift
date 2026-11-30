import SwiftUI
import ThinkTodoCore

/// 월 달력: 날짜마다 완료/전체를 보이고, 날짜를 누르면 `onSelect`로 알린 뒤 닫힌다(하루 화면이 그 날로 바뀐다).
struct MonthView: View {
  @Bindable var model: MonthViewModel
  let onSelect: (CalendarDate) -> Void

  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var scenePhase

  private static let weekdayNames = ["일", "월", "화", "수", "목", "금", "토"]
  private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

  var body: some View {
    VStack(spacing: DesignTokens.Spacing.small) {
      header
      LazyVGrid(columns: columns, spacing: 0) {
        ForEach(Self.weekdayNames, id: \.self) { name in
          Text(name)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
      }
      LazyVGrid(columns: columns, spacing: DesignTokens.Spacing.small) {
        ForEach(Array(model.cells.enumerated()), id: \.offset) { _, date in
          if let date {
            dayCell(date)
          } else {
            Color.clear.frame(height: 52)
          }
        }
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, DesignTokens.Spacing.small)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.background.ignoresSafeArea() }
    .navigationTitle("달력")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .task { await model.load() }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { Task { await model.load() } }
    }
    .alert(
      "확인해 주세요",
      isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
    ) {
      Button("확인", role: .cancel) {}
    } message: {
      Text(model.errorMessage ?? "")
    }
  }

  private var header: some View {
    HStack {
      Button { Task { await model.moveMonth(by: -1) } } label: { Image(systemName: "chevron.left") }
        .accessibilityLabel("이전 달")
      Spacer()
      Button { Task { await model.goToThisMonth() } } label: {
        Text("\(String(model.year))년 \(model.month)월").font(.headline)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("이번 달로")
      Spacer()
      Button { Task { await model.moveMonth(by: 1) } } label: { Image(systemName: "chevron.right") }
        .accessibilityLabel("다음 달")
    }
    .padding(.horizontal, DesignTokens.Spacing.medium)
    .padding(.vertical, DesignTokens.Spacing.small)
  }

  private func dayCell(_ date: CalendarDate) -> some View {
    // 이 작업에서는 숫자 표시를 그대로 둔다(링은 뒤 작업이 그린다).
    let counts = model.progress(on: date).map { (done: $0.done, total: $0.total) }
    let isToday = date == .today()
    let allDone = counts.map { $0.total > 0 && $0.done == $0.total } ?? false
    return Button {
      onSelect(date)
      dismiss()
    } label: {
      VStack(spacing: 2) {
        Text("\(date.day)")
          .font(.body)
          .foregroundStyle(isToday ? DesignTokens.accent : Color.primary)
          .fontWeight(isToday ? .bold : .regular)
        if let counts {
          Text("\(counts.done)/\(counts.total)")
            .font(.caption2)
            .foregroundStyle(allDone ? DesignTokens.done : Color.secondary)
        } else {
          // 할 일이 없는 날도 칸 높이는 같게 둔다.
          Text(" ").font(.caption2)
        }
      }
      .frame(maxWidth: .infinity, minHeight: 52)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(accessibilityText(date, counts))
  }

  private func accessibilityText(_ date: CalendarDate, _ counts: (done: Int, total: Int)?) -> String {
    let day = date.koreanText(.dateTime.month().day().weekday(.wide))
    guard let counts else { return day }
    return "\(day), \(counts.total)개 중 \(counts.done)개 완료"
  }
}
