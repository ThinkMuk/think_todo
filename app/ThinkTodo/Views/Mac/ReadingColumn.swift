#if os(macOS)
  import SwiftUI

  /// 읽을거리 칸: 카드 셋(GeekNews, Hacker News, 매일메일)이 칸 높이를 삼등분해 세로로 쌓인다.
  /// 카드 사이는 칸 사이와 같은 간격이다. 카드는 각자 상자라 이 칸 자체에는 상자를 두르지 않는다.
  struct ReadingColumn: View {
    let screens: AppScreens

    var body: some View {
      GeometryReader { proxy in
        let gap = MacLayout.columnGap
        let height = max(0, (proxy.size.height - gap * 2) / 3)
        VStack(spacing: gap) {
          NewsCard(screens: screens, model: screens.feeds.geekNews).frame(height: height)
          NewsCard(screens: screens, model: screens.feeds.hackerNews).frame(height: height)
          MaeilCard(screens: screens, model: screens.feeds.maeil).frame(height: height)
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("읽을거리")
    }
  }
#endif
