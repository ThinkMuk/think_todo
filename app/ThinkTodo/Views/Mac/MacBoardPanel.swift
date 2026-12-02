#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 사이드바 오른쪽의 칸들. 넓은 창은 오늘 · 읽을거리 · 채용, 좁은 창은 오늘 · 곁 칸이고, 할 일을 고르면 상세가 읽을거리(곁 칸) 자리를 대신한다.
  /// 칸은 각자 상자(면, 테두리, 둥근 모서리)이고 칸 사이는 비어 있다. 폭은 `MacLayout`이 정한다(오늘 칸이 나머지를 받는다).
  struct MacBoardPanel: View {
    let screens: AppScreens
    let layout: MacLayout
    /// 창 폭. 칸 폭을 계산하는 데 쓴다(사이드바와 오른쪽 여백까지 포함한 값).
    let windowWidth: CGFloat
    let filter: CategoryFilter
    @Binding var selection: MacSelection?
    let onOpenSettings: () -> Void

    private var picked: CalendarDate { screens.picked.date }

    var body: some View {
      let widths = layout.widths(windowWidth: windowWidth)
      HStack(spacing: MacLayout.columnGap) {
        ForEach(layout.columns, id: \.self) { column in
          content(for: column)
            .frame(width: widths[column] ?? 0)
            .frame(maxHeight: .infinity)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func content(for column: MacLayout.Column) -> some View {
      switch column {
      case .today:
        PickedDayColumn(screens: screens, filter: filter, selection: $selection)
          .macBox()
          .accessibilityElement(children: .contain)
          .accessibilityLabel("고른 날 \(MacText.fullDay(picked))")
      case .reading:
        ReadingColumn(screens: screens)
      case .jobs:
        JobsColumn(screens: screens, onOpenSettings: onOpenSettings)
      case .aside:
        MacAsideSwitch(screens: screens, onOpenSettings: onOpenSettings)
      case .detail:
        MacDetailSlot(screens: screens, selection: $selection, layout: layout)
          .macBox()
          .accessibilityElement(children: .contain)
          .accessibilityLabel("할 일 상세")
      }
    }
  }
#endif
