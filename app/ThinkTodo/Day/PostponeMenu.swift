import SwiftUI
import ThinkTodoCore

/// 할 일을 미루는 메뉴: "내일로"(그 할 일 날짜의 다음 날)와 "날짜 고르기"(달력에서 고른 날).
/// 실제로 옮기는 일(코어 `postpone`)은 `onPostpone`을 받는 쪽이 한다.
struct PostponeMenu: View {
  /// 지금 그 할 일이 있는 날짜.
  let date: CalendarDate
  let onPostpone: (CalendarDate) -> Void

  @State private var isPicking = false
  @State private var picked: Date = .now

  var body: some View {
    Menu {
      Button("내일로") { onPostpone(date.adding(days: 1)) }
      Button("날짜 고르기") {
        picked = date.adding(days: 1).startOfDay ?? .now
        isPicking = true
      }
    } label: {
      Label("미루기", systemImage: "calendar.badge.clock")
    }
    .sheet(isPresented: $isPicking) {
      NavigationStack {
        DatePicker("날짜", selection: $picked, displayedComponents: .date)
          .datePickerStyle(.graphical)
          .environment(\.locale, Locale(identifier: "ko_KR"))
          .padding(DesignTokens.Spacing.medium)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
          .background { DesignTokens.background.ignoresSafeArea() }
          .navigationTitle("날짜 고르기")
          #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
          #endif
          .toolbar {
            ToolbarItem(placement: .cancellationAction) {
              Button("취소") { isPicking = false }
            }
            ToolbarItem(placement: .confirmationAction) {
              Button("옮기기") {
                isPicking = false
                onPostpone(CalendarDate(picked))
              }
            }
          }
      }
      .presentationDetents([.medium, .large])
    }
  }
}
