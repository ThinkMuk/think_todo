#if os(macOS)
  import SwiftUI

  /// 좁은 창의 곁 칸. 읽을거리와 채용을 한 칸에서 오간다. 다음 단계가 채우고, 지금은 읽을거리 칸만 둔다.
  struct MacAsideSwitch: View {
    let screens: AppScreens
    let onOpenSettings: () -> Void

    var body: some View {
      ReadingColumn(screens: screens)
    }
  }
#endif
