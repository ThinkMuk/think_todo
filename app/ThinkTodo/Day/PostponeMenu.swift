import SwiftUI
import ThinkTodoCore

/// 할 일을 미루는 버튼들: `PostponePlan`의 빠른 미루기마다 아이콘 하나(오늘 이후의 할 일은 "내일로"=그 날짜의 다음 날,
/// 지난 날짜의 할 일은 "오늘로"와 "내일로")와 글자 "미루기"(달력에서 고른 날).
/// 실제로 옮기는 일(코어 `postpone`)은 `onPostpone`을 받는 쪽이 한다.
/// "미루기"는 iOS에서는 시스템 날짜 고르기 시트, 맥에서는 단추에 붙는 팝오버(`PostponeDatePicker`)를 연다.
struct PostponeMenu: View {
  /// 지금 그 할 일이 있는 날짜.
  let date: CalendarDate
  /// 오늘 날짜. 지난 날짜의 할 일을 어디로 미룰지 정한다(`PostponePlan`).
  let today: CalendarDate
  #if os(macOS)
    /// 날짜 고르기가 읽을 달 모델을 만든다(받은 날이 속한 달을 보여 준다). 사이드바의 달과 따로 만든다(`AppScreens.makePostponeMonth`).
    let makePickerMonth: (CalendarDate) -> MonthViewModel
  #endif
  let onPostpone: (CalendarDate) -> Void

  @State private var isPicking = false
  #if os(iOS)
    @State private var picked: Date = .now
  #else
    /// 열 때마다 새로 만드는 날짜 고르기의 달 모델. 열려 있는 동안 뷰가 다시 그려져도 그대로다.
    @State private var pickerMonth: MonthViewModel?
    /// "미루기" 단추의 키보드 초점. 팝오버가 닫히면 여기로 돌아온다.
    @FocusState private var pickButtonFocused: Bool
  #endif

  private var plan: PostponePlan { PostponePlan.make(todoDate: date, today: today) }

  var body: some View {
    HStack(spacing: DesignTokens.Space.xxs) {
      ForEach(plan.quick, id: \.action) { item in
        IconButton(item.action) { onPostpone(item.date) }
      }
      pickButton
    }
    #if os(iOS)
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
    #endif
  }

  /// "미루기" 단추. 맥은 이 단추에 날짜 고르기 팝오버가 붙는다.
  @ViewBuilder
  private var pickButton: some View {
    let button = Button(AppAction.postponePick.title) {
      #if os(iOS)
        picked = plan.pickerDefault.startOfDay ?? .now
      #else
        // 열리면 처음 고를 날(`PostponePickerState`)이 속한 달이 보인다.
        pickerMonth = makePickerMonth(PostponePickerState(todoDate: date, today: today).selected)
      #endif
      isPicking = true
    }
    .buttonStyle(.app(.secondary, size: .compact))
    .accessibilityLabel(AppAction.postponePick.accessibilityLabel)
    #if os(macOS)
      button
        .focused($pickButtonFocused)
        .popover(isPresented: $isPicking) {
          if let pickerMonth {
            PostponeDatePicker(
              todoDate: date, today: today, month: pickerMonth,
              onMove: { target in
                // 옮긴 뒤 이 팝오버와 상세 모달이 함께 닫힌다(모달은 `onPostpone` 쪽이 닫는다).
                isPicking = false
                onPostpone(target)
              },
              onClose: { isPicking = false })
          }
        }
        .onChange(of: isPicking) { _, picking in
          if !picking { pickButtonFocused = true }
        }
    #else
      button
    #endif
  }
}
