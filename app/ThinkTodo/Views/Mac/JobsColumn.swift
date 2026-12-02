#if os(macOS)
  import SwiftUI

  /// 채용 칸. 다음 단계가 채운다(설정 열기 단추도 그때 쓴다). 지금은 같은 모양의 빈 상자와 이름만 둔다.
  struct JobsColumn: View {
    let screens: AppScreens
    let onOpenSettings: () -> Void

    var body: some View {
      Color.clear
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .macBox()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("채용공고")
    }
  }
#endif
