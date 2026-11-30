import SwiftUI
import ThinkTodoCore

/// 오늘 화면의 내용(플랫폼 공용). 내비게이션 컨테이너는 쓰는 쪽이 준다.
/// 항상 오늘이다. 다른 날은 달력에서 본다. 제목 아래에 날짜와 완료/전체를 보인다.
struct TodayScreen: View {
  let screens: AppScreens

  init(screens: AppScreens) {
    self.screens = screens
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      DayListView(model: screens.today) { TodaySummarySlot() }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.background.ignoresSafeArea() }
    .navigationTitle("오늘 할 일")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
  }

  /// "12월 1일 화요일"과 `완료/전체`. 부제목 자리가 iOS 17에는 없어 목록 위 한 줄로 둔다.
  private var header: some View {
    let snapshot = screens.today.snapshot
    return HStack {
      Text(screens.todayDate.koreanText(.dateTime.month().day().weekday(.wide)))
      Spacer()
      Text("\(snapshot.doneCount)/\(snapshot.totalCount)")
    }
    .font(.subheadline)
    .foregroundStyle(.secondary)
    .padding(.horizontal, DesignTokens.Spacing.medium)
    .padding(.vertical, DesignTokens.Spacing.small)
  }
}

/// 2단계 요약 카드가 들어올 자리. 1단계에는 내용이 없어 아무것도 그리지 않는다.
struct TodaySummarySlot: View {
  var body: some View {
    EmptyView()
  }
}
