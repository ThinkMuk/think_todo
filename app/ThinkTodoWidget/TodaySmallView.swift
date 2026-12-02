import SwiftUI
import ThinkTodoCore
import WidgetKit

/// 소형: 위에 "오늘"과 날짜, 가운데 링(남은 개수), 아래 한 줄. 목록도 체크도 없다. 치수는 `WidgetMetrics.Small`(설계 3.3절)이 정한다.
/// 누를 곳이 하나뿐이라 이 뷰를 쓰는 쪽이 `widgetURL(TodayLink.add)`를 단다(설계 결정 ⑦).
struct TodaySmallView: View {
  private typealias Metrics = WidgetMetrics.Small

  /// 아래 글 한 줄 높이. 126 = 16 + 8 + 80 + 8 + 14.
  private static let captionHeight: CGFloat = 14

  let entry: TodayEntry
  let theme: WidgetTheme

  private var progress: TodayProgress? {
    if case .todos(let rows) = entry.content { TodayProgress(rows: rows) } else { nil }
  }

  var body: some View {
    GeometryReader { proxy in
      // 안쪽 높이가 126보다 낮은 화면(작은 기기)에서는 링이 줄어 머리와 아래 글이 함께 들어간다.
      let free = proxy.size.height - Metrics.headerHeight - Self.captionHeight - 2 * Metrics.headerGap
      let diameter = max(0, min(Metrics.ringSize, free))
      VStack(spacing: 0) {
        header
        Spacer(minLength: Metrics.headerGap)
        WidgetDial(
          progress: progress, diameter: diameter, lineWidth: Metrics.ringLineWidth * diameter / Metrics.ringSize,
          empty: .plus, theme: theme
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress?.accessibilityLabel ?? "저장소를 열지 못했어요")
        Spacer(minLength: Metrics.headerGap)
        Text(caption)
          .font(WidgetFont.text(12))
          .foregroundStyle(theme.textSecondary)
          .lineLimit(1)
          .minimumScaleFactor(0.85)
          .frame(height: Self.captionHeight)
          // 링의 말과 같은 내용이라 따로 읽지 않는다.
          .accessibilityHidden(true)
      }
      .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
    }
  }

  private var header: some View {
    HStack(alignment: .firstTextBaseline) {
      Text("오늘")
        .font(WidgetFont.text(13, .medium))
        .foregroundStyle(theme.textPrimary)
      Spacer(minLength: 0)
      Text(TodayDateText.short(entry.today))
        .font(WidgetFont.text(12))
        .foregroundStyle(theme.textMuted)
    }
    .frame(height: Metrics.headerHeight)
  }

  private var caption: String {
    guard let progress else { return "불러오지 못했어요" }
    if progress.isEmpty { return "할 일을 적어 보세요" }
    if progress.isAllDone { return "모두 완료" }
    return "\(progress.remaining)개 남음"
  }
}
