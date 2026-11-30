import SwiftUI
import ThinkTodoCore

/// 달력 화면의 내용(iOS 배치). 위는 월 달력, 아래는 고른 날의 하루 목록.
/// 날짜를 눌러도 화면은 닫히지 않고 아래 목록만 바뀐다. 달을 넘겨도 고른 날은 그대로다.
struct CalendarScreen: View {
  let screens: AppScreens

  init(screens: AppScreens) {
    self.screens = screens
  }

  var body: some View {
    VStack(spacing: 0) {
      MonthView(model: screens.month, selected: screens.picked.date, today: screens.todayDate) { date in
        Task { await screens.pick(date) }
      }
      // 달력은 내용 높이만 차지하고 남는 높이를 모두 목록에 준다.
      .fixedSize(horizontal: false, vertical: true)
      DayListView(model: screens.picked)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.background.ignoresSafeArea() }
    .navigationTitle(screens.picked.date.koreanText(.dateTime.month().day().weekday(.wide)))
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }
}
