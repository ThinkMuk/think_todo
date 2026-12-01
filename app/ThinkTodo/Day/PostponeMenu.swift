import SwiftUI
import ThinkTodoCore

/// 할 일을 미루는 두 버튼: 아이콘 "내일로"(그 할 일 날짜의 다음 날)와 글자 "미루기"(달력에서 고른 날).
/// 실제로 옮기는 일(코어 `postpone`)은 `onPostpone`을 받는 쪽이 한다.
struct PostponeMenu: View {
  /// 지금 그 할 일이 있는 날짜.
  let date: CalendarDate
  let onPostpone: (CalendarDate) -> Void

  @State private var isPicking = false
  @State private var picked: Date = .now

  var body: some View {
    HStack(spacing: DesignTokens.Space.xxs) {
      IconButton(.postponeTomorrow) { onPostpone(date.adding(days: 1)) }
      Button(AppAction.postponePick.title) {
        picked = date.adding(days: 1).startOfDay ?? .now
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
                .buttonStyle(.app(.plain, size: .compact))
            }
            ToolbarItem(placement: .confirmationAction) {
              Button("옮기기") {
                isPicking = false
                onPostpone(CalendarDate(picked))
              }
              .buttonStyle(.app(.secondary, size: .compact))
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
