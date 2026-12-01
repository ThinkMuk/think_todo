import SwiftUI
import ThinkTodoCore

/// 할 일을 미루는 버튼들: `PostponePlan`의 빠른 미루기마다 아이콘 하나(오늘 이후의 할 일은 "내일로"=그 날짜의 다음 날,
/// 지난 날짜의 할 일은 "오늘로"와 "내일로")와 글자 "미루기"(달력에서 고른 날).
/// 실제로 옮기는 일(코어 `postpone`)은 `onPostpone`을 받는 쪽이 한다.
struct PostponeMenu: View {
  /// 지금 그 할 일이 있는 날짜.
  let date: CalendarDate
  /// 오늘 날짜. 지난 날짜의 할 일을 어디로 미룰지 정한다(`PostponePlan`).
  let today: CalendarDate
  let onPostpone: (CalendarDate) -> Void

  @State private var isPicking = false
  @State private var picked: Date = .now

  private var plan: PostponePlan { PostponePlan.make(todoDate: date, today: today) }

  var body: some View {
    HStack(spacing: DesignTokens.Space.xxs) {
      ForEach(plan.quick, id: \.action) { item in
        IconButton(item.action) { onPostpone(item.date) }
      }
      Button(AppAction.postponePick.title) {
        picked = plan.pickerDefault.startOfDay ?? .now
        isPicking = true
      }
      .buttonStyle(.app(.secondary, size: .compact))
      .accessibilityLabel(AppAction.postponePick.accessibilityLabel)
    }
    .sheet(isPresented: $isPicking) {
      NavigationStack {
        DatePicker("날짜", selection: $picked, displayedComponents: .date)
          .datePickerStyle(.graphical)
          .environment(\.locale, Locale(identifier: "ko_KR"))
          .tint(DesignTokens.Palette.brandBright)
          .padding(DesignTokens.Space.md)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
          .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
          .navigationTitle(AppAction.postponePick.title)
          #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
          #endif
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("취소") { isPicking = false }
                .toolbarTextButton(.regular)
            }
            ToolbarItem(placement: .confirmationAction) {
              Button("옮기기") {
                isPicking = false
                onPostpone(CalendarDate(picked))
              }
              .toolbarTextButton(.primary)
            }
          }
      }
      // 6주 달에서 .medium은 달력 아래 날짜 줄이 잘려(SE) 큰 높이 하나만 쓴다.
      .presentationDetents([.large])
      .presentationBackground(DesignTokens.Palette.canvas)
      .presentationCornerRadius(DesignTokens.Radius.sheet)
    }
  }
}
