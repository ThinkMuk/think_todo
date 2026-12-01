#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 고른 날 옆의 전날·다음 날 칸. 가볍게 훑는 용도라 입력 줄과 카테고리 머리글 없이 할 일 줄만 쌓는다.
  /// 머리를 누르면 그날을 고르고, 머리의 `+`는 그날을 고르고 입력 줄에 포커스를 준다. 행은 체크와 제목뿐이다(메모 표시 없음).
  /// 사이드바의 카테고리 거르기는 여기에도 같이 걸린다.
  struct SideDayColumn: View {
    let model: DayViewModel
    let today: CalendarDate
    let filter: CategoryFilter
    @Binding var selection: MacSelection?
    let onPick: (CalendarDate) -> Void
    let onAddTo: (CalendarDate) -> Void

    private static var hairlineInset: CGFloat { DesignTokens.Size.hitTarget + DesignTokens.Space.sm }

    /// 거른 묶음의 할 일을 카테고리 색과 함께 한 줄로 편 것.
    private var rows: [(todo: Todo, colorHex: String?)] {
      filter.apply(to: model.snapshot.groups).flatMap { group in
        group.todos.map { (todo: $0, colorHex: group.category?.color) }
      }
    }

    var body: some View {
      let rows = rows
      return VStack(alignment: .leading, spacing: 0) {
        head
        ScrollView {
          VStack(spacing: 0) {
            ForEach(rows, id: \.todo.id) { item in
              row(item.todo, colorHex: item.colorHex, isLast: item.todo.id == rows.last?.todo.id)
            }
            // 날짜를 막 바꾸어 아직 읽는 중일 때(스냅샷 날짜가 다를 때)는 빈 안내를 띄우지 않는다.
            if rows.isEmpty && model.snapshot.date == model.date {
              Text("기록 없음")
                .font(DesignTokens.Typography.caption)
                .foregroundStyle(DesignTokens.Palette.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, DesignTokens.Space.sm)
            }
          }
          .padding(.horizontal, DesignTokens.Space.md)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: 머리

    private var head: some View {
      let counts = filter.counts(in: model.snapshot)
      let date = model.date
      return HStack(alignment: .top, spacing: DesignTokens.Space.xs) {
        Button {
          onPick(date)
        } label: {
          MacColumnTitle(
            title: MacText.monthDay(date),
            subtitle: MacText.subtitle(MacText.weekday(date), done: counts.done, total: counts.total),
            titleFont: DesignTokens.Typography.heading
          )
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(MacText.fullDay(date)) 고르기")
        IconButton(.add) { onAddTo(date) }
          .accessibilityLabel("\(MacText.monthDay(date))에 할 일 추가")
      }
      .padding(.horizontal, DesignTokens.Space.md)
      .padding(.top, DesignTokens.Space.md)
      .padding(.bottom, DesignTokens.Space.sm)
    }

    // MARK: 행

    private func row(_ todo: Todo, colorHex: String?, isLast: Bool) -> some View {
      let target = MacSelection(id: todo.id, origin: .day(model.date))
      let isSelected = selection == target
      return ListRowFrame(isSelected: isSelected) {
        CheckToggle(
          isDone: todo.isDone, colorHex: colorHex,
          background: isSelected ? DesignTokens.Palette.Hex.selectedFill : DesignTokens.Palette.Hex.surface
        ) {
          Task { await model.toggle(todo.id) }
        }
      } content: {
        Text(todo.title)
          .font(DesignTokens.Typography.body)
          .foregroundStyle(todo.isDone ? DesignTokens.Palette.textSecondary : DesignTokens.Palette.textPrimary)
          .strikethrough(todo.isDone)
          .lineLimit(2)
      }
      .overlay(alignment: .bottom) {
        if !isLast { Hairline(leadingInset: Self.hairlineInset) }
      }
      .contentShape(Rectangle())
      .onTapGesture { $selection.toggle(target) }
      .accessibilityAddTraits(.isButton)
      .macTodoMenu(model: model, todo: todo, today: today)
    }
  }
#endif
