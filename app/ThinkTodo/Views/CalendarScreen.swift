import SwiftUI
import ThinkTodoCore

/// 달력 화면의 내용. iOS는 위에 월 달력, 아래에 고른 날의 하루 목록. 맥(선택 바인딩을 줄 때)은 왼쪽 달력, 오른쪽 고른 날 목록.
/// 날짜를 눌러도 화면은 닫히지 않고 목록만 바뀐다. 달을 넘겨도 고른 날은 그대로다.
struct CalendarScreen: View {
  let screens: AppScreens
  /// 맥에서만 준다. 있으면 행을 눌러 `selection`에 id를 넣고(오른쪽 상세 칸), 없으면 행이 상세로 밀려 들어간다.
  private let selection: Binding<UUID?>?

  init(screens: AppScreens) {
    self.screens = screens
    selection = nil
  }

  init(screens: AppScreens, selection: Binding<UUID?>) {
    self.screens = screens
    self.selection = selection
  }

  var body: some View {
    layout
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
      .navigationTitle(screens.picked.date.koreanText(.dateTime.month().day().weekday(.wide)))
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
  }

  @ViewBuilder
  private var layout: some View {
    if let selection {
      // 달력은 칸 너비에 맞춰 커지고 위에 붙는다. 상세 칸은 쓰는 쪽이 오른쪽에 따로 둔다.
      HStack(spacing: 0) {
        monthView
          .frame(minWidth: 320, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        DayListView(model: screens.picked, selection: selection)
          .frame(minWidth: 280, maxWidth: .infinity)
      }
    } else {
      VStack(spacing: 0) {
        monthView
          // 달력은 내용 높이만 차지하고 남는 높이를 모두 목록에 준다.
          .fixedSize(horizontal: false, vertical: true)
        DayListView(model: screens.picked)
      }
    }
  }

  private var monthView: some View {
    MonthView(model: screens.month, selected: screens.picked.date, today: screens.todayDate) { date in
      // 다른 날을 고르면 앞 날의 할 일은 새 목록에 없으므로 상세 칸의 선택을 지운다. 같은 날을 다시 누르면 그대로 둔다.
      if date != screens.picked.date { selection?.wrappedValue = nil }
      Task { await screens.pick(date) }
    }
  }
}
