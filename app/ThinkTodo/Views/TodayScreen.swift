import SwiftUI
import ThinkTodoCore

/// 오늘 화면의 내용(플랫폼 공용). 내비게이션 컨테이너는 쓰는 쪽이 준다.
/// 항상 오늘이다. 다른 날은 달력에서 본다. 목록 위에 큰 제목 "오늘", 그 아래 날짜, 오른쪽에 완료/전체를 보인다.
struct TodayScreen: View {
  let screens: AppScreens
  /// 맥에서만 준다. 있으면 행을 눌러 `selection`에 id를 넣고(오른쪽 상세 칸), 없으면 행이 상세로 밀려 들어간다.
  private let selection: Binding<UUID?>?
  /// 머리의 `+`가 켠다. 켜진 값으로 무엇을 열지(빠른 메모 시트 등)는 쓰는 쪽(루트)이 정한다.
  private let isAddPresented: Binding<Bool>

  init(screens: AppScreens, isAddPresented: Binding<Bool>) {
    self.screens = screens
    selection = nil
    self.isAddPresented = isAddPresented
  }

  init(screens: AppScreens, selection: Binding<UUID?>, isAddPresented: Binding<Bool>) {
    self.screens = screens
    self.selection = selection
    self.isAddPresented = isAddPresented
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      list
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    // 제목은 위 머리글에 크게 있다. 이 글자는 상세 화면의 "뒤로" 이름과 맥의 창 제목으로만 남기고, iOS 막대에는 비워 둔다.
    .navigationTitle("오늘")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .principal) { Text(verbatim: "") } }
    #endif
    .canvasNavigationBar()
  }

  private var list: some View {
    TodayBriefingList(model: screens.today, today: screens.todayDate, selection: selection)
  }

  /// `완료/전체` 글꼴. 맥은 글자 크기 기준이 작아(본문 13) 큰 숫자(22)가 제목 "오늘"(26)과 다투므로 한 단계 낮춘 `title`을 쓴다.
  private var countFont: Font {
    #if os(macOS)
      DesignTokens.Typography.title
    #else
      DesignTokens.Typography.number
    #endif
  }

  /// 큰 제목 "오늘", 그 아래 "12월 1일 화요일", 오른쪽에 `완료/전체`와 `+`. 부제목 자리가 iOS 17에는 없어 목록 위에 직접 쌓는다.
  /// 읽기 묶음(머리글)은 제목·날짜·`완료/전체`까지다. `+`는 따로 눌리는 버튼이라 묶음 밖에 둔다.
  private var header: some View {
    let snapshot = screens.today.snapshot
    return HStack(alignment: .center, spacing: DesignTokens.Space.md) {
      HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Space.md) {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          Text("오늘")
            .font(DesignTokens.Typography.display)
            .foregroundStyle(DesignTokens.Palette.textPrimary)
          Text(screens.todayDate.koreanText(.dateTime.month().day().weekday(.wide)))
            .font(DesignTokens.Typography.label)
            .foregroundStyle(DesignTokens.Palette.textSecondary)
        }
        Spacer(minLength: 0)
        Text("\(snapshot.doneCount)/\(snapshot.totalCount)")
          .font(countFont)
          .monospacedDigit()
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .accessibilityLabel("\(snapshot.totalCount)개 중 \(snapshot.doneCount)개 완료")
      }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)
      IconButton(.add) { isAddPresented.wrappedValue = true }
    }
    .padding(.horizontal, DesignTokens.Space.md)
    .padding(.top, DesignTokens.Space.sm)
    .padding(.bottom, DesignTokens.Space.xs)
  }
}

/// 2단계 요약 카드가 들어올 자리. 1단계에는 내용이 없어 아무것도 그리지 않는다.
struct TodaySummarySlot: View {
  var body: some View {
    EmptyView()
  }
}
