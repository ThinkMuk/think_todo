import SwiftUI

/// 지금은 빈 하루 화면이다. A2가 `Day/`에 진짜 화면을 만들어 이 자리에 붙인다.
struct RootView: View {
  var body: some View {
    NavigationStack {
      ContentUnavailableView("할 일 없음", systemImage: "checklist")
        .navigationTitle(Date.now.formatted(.dateTime.month().day().weekday(.wide)))
        // 스택 바깥에 칠하면 스택 루트의 시스템 배경이 가린다. 내용을 창 전체로 늘리고 안전 영역까지 칠한다.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { DesignTokens.background.ignoresSafeArea() }
    }
  }
}

#Preview {
  RootView()
}
