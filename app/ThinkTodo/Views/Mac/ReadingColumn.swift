#if os(macOS)
  import SwiftUI

  /// 읽을거리 칸. 다음 단계가 채운다. 지금은 같은 모양의 빈 상자와 이름만 둔다.
  struct ReadingColumn: View {
    let screens: AppScreens

    var body: some View {
      Color.clear
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .macBox()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("읽을거리")
    }
  }
#endif
