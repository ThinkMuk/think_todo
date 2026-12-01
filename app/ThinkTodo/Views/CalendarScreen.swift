import SwiftUI
import ThinkTodoCore

/// 달력 화면의 내용. iOS는 월 달력이 고른 날의 하루 목록 맨 위 줄이라 둘이 같이 스크롤된다(작은 화면에서 목록이 가려지지 않게).
/// 맥(선택 바인딩을 줄 때)은 왼쪽 달력, 오른쪽 고른 날 목록.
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
      // 달력이 목록 맨 위 줄이라 스크롤하면 막대 아래로 올라간다. 막대 바탕을 canvas로 채워 비치지 않게 한다.
      .canvasNavigationBar()
      // 월 달력의 읽기 오류. 달력이 목록 행 안에 있어 스크롤로 사라져도 뜨도록 목록 바깥(iOS·맥 공통)에서 띄운다.
      .alert(
        "문제가 생겼어요",
        isPresented: Binding(
          get: { screens.month.errorMessage != nil }, set: { if !$0 { screens.month.dismissError() } })
      ) {
        Button("확인", role: .cancel) {}
      } message: {
        Text(screens.month.errorMessage ?? "")
      }
  }

  @ViewBuilder
  private var layout: some View {
    if let selection {
      // 달력은 칸 너비에 맞춰 커지고 위에 붙는다. 상세 칸은 쓰는 쪽이 오른쪽에 따로 둔다.
      // 두 칸에 최소 너비를 주지 않는다. 주면 분할 뷰가 가운데 칸을 그만큼(과 조금 더) 넓게 잡아,
      // 상세 칸을 열었을 때 창 밖으로 밀려 닫기와 삭제가 잘린다. 좁아지는 한계는 창의 최소 너비(`MacRoot`)가 막는다.
      HStack(spacing: 0) {
        monthView
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        DayListView(model: screens.picked, selection: selection)
          .frame(maxWidth: .infinity)
      }
    } else {
      DayListView(model: screens.picked, header: { monthView })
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
