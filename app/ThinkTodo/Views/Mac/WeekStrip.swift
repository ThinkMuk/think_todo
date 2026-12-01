#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 패널 위쪽의 주간 띠: 보이는 주의 7일. 칸을 누르면 그날을 고른다.
  /// 읽기는 `WeekViewModel`의 주간 요약이다(카테고리 거르기가 걸려 있으면 그 카테고리의 수만 센다).
  struct WeekStrip: View {
    let days: [CalendarDate]
    let summary: WeekSummary
    let today: CalendarDate
    let picked: CalendarDate
    let onPick: (CalendarDate) -> Void

    var body: some View {
      HStack(spacing: 0) {
        ForEach(days, id: \.self) { date in
          // 주를 막 넘긴 직후에는 요약이 앞 주 것일 수 있다. 칸의 날짜와 맞는 날만 읽고, 없으면 0으로 둔다.
          let day = summary.days.first { $0.date == date }
          WeekDayCell(
            date: date, total: day?.total ?? 0, done: day?.done ?? 0, isToday: date == today,
            isPicked: date == picked
          ) {
            onPick(date)
          }
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("주간 띠")
    }
  }
#endif
