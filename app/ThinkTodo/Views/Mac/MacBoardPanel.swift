#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 사이드바 오른쪽의 큰 패널(`surface`, `Radius.sheet`). 위에서 아래로 주 머리(주 범위, ‹ 오늘 ›), 주간 띠, 칸들이다.
  /// 칸은 `MacLayout`이 정한다. 상세(280)와 곁 칸(300)은 고정 폭이고, 나머지 폭을 고른 날 칸과 옆 날 칸이 1.7 : 1로 나눈다.
  struct MacBoardPanel: View {
    let screens: AppScreens
    let layout: MacLayout
    let filter: CategoryFilter
    @Binding var selection: MacSelection?
    let focusToken: Int
    let onPick: (CalendarDate) -> Void
    let onAddTo: (CalendarDate) -> Void

    /// 고른 날 칸이 옆 날 칸보다 넓은 비율(설계 3절).
    private static let pickedWeight: CGFloat = 1.7
    /// 칸 사이 세로 구분선 굵기.
    private static let dividerWidth: CGFloat = 1

    private var today: CalendarDate { screens.todayDate }
    private var picked: CalendarDate { screens.picked.date }

    var body: some View {
      VStack(spacing: 0) {
        head
        WeekStrip(
          days: screens.week.days, summary: screens.week.summary(filter: filter), today: today, picked: picked,
          onPick: onPick
        )
        .padding(.horizontal, DesignTokens.Space.md)
        .padding(.bottom, DesignTokens.Space.sm)
        Hairline()
        columns
      }
      .background(DesignTokens.Palette.surface, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.sheet))
      // 목록이 둥근 모서리 밖으로 번지지 않게 자른다.
      .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.sheet))
    }

    // MARK: 주 머리

    private var head: some View {
      HStack(spacing: DesignTokens.Space.xs) {
        Text(WeekRange.title(screens.week.days))
          .font(DesignTokens.Typography.title)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .lineLimit(1)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: DesignTokens.Space.md)
        IconButton(systemName: "chevron.left", accessibilityLabel: "이전 주") {
          onPick(picked.adding(days: -7))
        }
        Button("오늘") { onPick(today) }
          .buttonStyle(.app(.secondary, size: .compact))
        IconButton(systemName: "chevron.right", accessibilityLabel: "다음 주") {
          onPick(picked.adding(days: 7))
        }
      }
      .padding(.horizontal, DesignTokens.Space.md)
      .padding(.top, DesignTokens.Space.md)
      .padding(.bottom, DesignTokens.Space.xs)
    }

    // MARK: 칸

    private var columns: some View {
      GeometryReader { proxy in
        let widths = columnWidths(total: proxy.size.width)
        HStack(spacing: 0) {
          ForEach(Array(layout.columns.enumerated()), id: \.element) { index, column in
            if index > 0 {
              Rectangle()
                .fill(DesignTokens.Palette.line)
                .frame(width: Self.dividerWidth)
                .accessibilityHidden(true)
            }
            content(for: column)
              .frame(width: widths[column] ?? 0)
              .accessibilityElement(children: .contain)
              .accessibilityLabel(label(for: column))
          }
        }
      }
    }

    @ViewBuilder
    private func content(for column: MacLayout.Column) -> some View {
      switch column {
      case .previous:
        SideDayColumn(
          model: screens.before, today: today, filter: filter, selection: $selection, onPick: onPick,
          onAddTo: onAddTo)
      case .picked:
        PickedDayColumn(
          screens: screens, layout: layout, filter: filter, selection: $selection, focusToken: focusToken)
      case .next:
        SideDayColumn(
          model: screens.after, today: today, filter: filter, selection: $selection, onPick: onPick,
          onAddTo: onAddTo)
      case .detail:
        MacDetailSlot(screens: screens, selection: $selection, layout: layout)
      case .aside:
        MacAsideColumn(screens: screens, filter: filter, selection: $selection)
      }
    }

    private func label(for column: MacLayout.Column) -> String {
      switch column {
      case .previous: "전날 \(MacText.monthDay(screens.before.date))"
      case .picked: "고른 날 \(MacText.fullDay(picked))"
      case .next: "다음 날 \(MacText.monthDay(screens.after.date))"
      case .detail: "할 일 상세"
      case .aside: "밀린 일과 루틴 후보"
      }
    }

    // MARK: 폭

    private static func fixedWidth(_ column: MacLayout.Column) -> CGFloat? {
      switch column {
      case .detail: MacLayout.detailWidth
      case .aside: MacLayout.asideWidth
      case .previous, .picked, .next: nil
      }
    }

    private static func weight(_ column: MacLayout.Column) -> CGFloat {
      column == .picked ? pickedWeight : 1
    }

    private static func minWidth(_ column: MacLayout.Column) -> CGFloat {
      column == .picked ? MacLayout.pickedMinWidth : MacLayout.sideDayMinWidth
    }

    /// 고정 폭 칸과 구분선을 뺀 나머지를 유동 칸이 비율대로 나눈다. 최소 폭 밑으로는 줄지 않는다.
    private func columnWidths(total: CGFloat) -> [MacLayout.Column: CGFloat] {
      let columns = layout.columns
      let dividers = CGFloat(columns.count - 1) * Self.dividerWidth
      let fixed = columns.compactMap(Self.fixedWidth).reduce(0, +)
      let flexible = columns.filter { Self.fixedWidth($0) == nil }
      let weightSum = flexible.map(Self.weight).reduce(0, +)
      let room = max(0, total - fixed - dividers)
      var widths: [MacLayout.Column: CGFloat] = [:]
      for column in columns {
        widths[column] =
          Self.fixedWidth(column) ?? max(Self.minWidth(column), room * Self.weight(column) / weightSum)
      }
      return widths
    }
  }
#endif
