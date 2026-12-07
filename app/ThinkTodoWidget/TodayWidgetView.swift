import AppIntents
import SwiftUI
import ThinkTodoCore
import WidgetKit

/// 크기별 화면. 홈 화면 세 크기(대·중·소)는 앱 색(다크 고정)으로 그리고, 스타일(기본·반투명)과 시스템 모드는 `WidgetTheme`이 가른다.
/// 잠금화면 두 크기는 시스템이 단색으로 그리므로 색 토큰을 쓰지 않는다.
/// 설정(`TodayWidget`)이 기본 여백을 끄므로 홈 화면 세 크기는 안쪽 여백 16을 여기서 직접 준다.
struct TodayWidgetView: View {
  @Environment(\.widgetFamily) private var family
  @Environment(\.widgetRenderingMode) private var renderingMode

  let entry: TodayEntry

  /// 시스템이 색을 걷어 내는 모드(`.fullColor`가 아닌 것)면 스타일과 상관없이 글자·링 값은 시스템 모드 값이다.
  /// 반투명 스타일이 `.accented`(홈 화면 모양 투명·색조)일 때만 거기에 초록 틴트가 더해진다.
  private var theme: WidgetTheme {
    WidgetTheme(style: entry.style, renderingMode: renderingMode)
  }

  var body: some View {
    switch family {
    // 잠금화면 크기는 iOS에만 있다(맥 WidgetKit에는 accessory family가 없다).
    #if os(iOS)
      case .accessoryCircular:
        TodayCircularView(content: entry.content)
          .containerBackground(for: .widget) { AccessoryWidgetBackground() }
          .widgetURL(TodayLink.add)
      case .accessoryRectangular:
        TodayRectangularView(content: entry.content)
          .containerBackground(for: .widget) { Color.clear }
          .widgetURL(TodayLink.add)
    #endif
    case .systemLarge:
      // 목록 머리와 빈 곳은 고른 날을 앱에서 연다. 달력 날짜와 체크, 추가 단추는 자기 동작이 먼저다.
      homeScreen { TodayLargeView(entry: entry, theme: theme) }
        .widgetURL(TodayLink.day(entry.selectedDay))
    case .systemMedium:
      homeScreen { TodayMediumView(entry: entry, theme: theme) }
    default:
      // 소형. 누를 곳이 하나뿐이라 전체가 빠른 메모를 연다.
      homeScreen { TodaySmallView(entry: entry, theme: theme) }
        .widgetURL(TodayLink.add)
    }
  }

  /// 홈 화면 세 크기의 공통 틀: 안쪽 여백, 다크 고정, 스타일이 정하는 바탕(`containerBackground`).
  /// 시스템 모드에서는 시스템이 이 바탕을 걷어 내고 자기 것으로 바꾼다. 그 위에서 색이 남는 곳은 `widgetAccentedRenderingMode(.fullColor)`를
  /// 붙인 이미지뿐이라, 반투명 스타일의 초록 틴트(`showsGlassTint`)는 바탕이 아니라 콘텐츠 맨 뒤(여백 바깥, 위젯 전체)에 깐다.
  private func homeScreen<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    ZStack {
      if theme.showsGlassTint {
        WidgetGlassTintLayer()
      }
      content()
        .padding(WidgetMetrics.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .environment(\.colorScheme, DesignTokens.colorScheme)
      .containerBackground(for: .widget) { WidgetBackground(mode: theme.mode) }
  }
}

#if os(iOS)
  // MARK: - 잠금화면

  /// 가는 링과 가운데 남은 개수(다 하면 체크). 시스템이 단색으로 칠하므로 색 토큰 없이 기본 전경과 `widgetAccentable`만 쓴다.
  /// 앱의 카테고리 그라디언트는 단색 변환에서 밝기 줄무늬가 되어 읽기 어려워 쓰지 않는다.
  private struct TodayCircularView: View {
    /// 링 두께.
    private static let lineWidth: CGFloat = 4
    /// 링 바깥이 위젯 가장자리에서 떨어지는 거리.
    private static let edgeInset: CGFloat = 3

    let content: TodayEntry.Content

    var body: some View {
      switch content {
      case .storeUnavailable:
        Image(systemName: "exclamationmark.triangle")
          .font(.system(size: 20, weight: .regular))
          .widgetAccentable()
          .accessibilityLabel("저장소를 열지 못했어요")
      case .todos(let rows):
        let progress = TodayProgress(rows: rows)
        GeometryReader { proxy in
          let diameter = max(0, min(proxy.size.width, proxy.size.height))
          ZStack {
            Circle().stroke(.primary.opacity(0.25), lineWidth: Self.lineWidth)
            if progress.fraction > 0 {
              Circle()
                .trim(from: 0, to: progress.fraction)
                .stroke(.primary, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            }
            center(progress: progress, diameter: diameter)
          }
          .padding(Self.edgeInset + Self.lineWidth / 2)
          .frame(width: diameter, height: diameter)
          .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress.accessibilityLabel)
      }
    }

    @ViewBuilder
    private func center(progress: TodayProgress, diameter: CGFloat) -> some View {
      if progress.isAllDone {
        Image(systemName: "checkmark")
          .font(.system(size: diameter * 0.3, weight: .medium))
          .widgetAccentable()
      } else if !progress.isEmpty {
        Text("\(progress.remaining)")
          .font(WidgetFont.number(diameter * 0.36))
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.5)
          .widgetAccentable()
          .frame(width: diameter * 0.6)
      }
    }
  }

  /// 안 한 할 일 두 줄(빈 원과 제목), 맨 아래에 "+ 메모"(남은 게 더 있으면 "· 외 n개"). 누르면 앱이 열려 빠른 메모가 뜬다(`widgetURL`).
  /// 할 일이 없으면 첫 줄이 안내 글이다.
  private struct TodayRectangularView: View {
    private static let lineHeight: CGFloat = 20

    let content: TodayEntry.Content

    var body: some View {
      let layout = TodayLayout(rows: pending, capacity: 2)
      VStack(alignment: .leading, spacing: 0) {
        if let note {
          Text(note)
            .font(WidgetFont.text(14))
            .lineLimit(1)
            .frame(height: Self.lineHeight, alignment: .leading)
        } else {
          ForEach(layout.visible) { row in
            HStack(spacing: 6) {
              Circle()
                .strokeBorder(.primary, lineWidth: 1.3)
                .frame(width: 11, height: 11)
                .accessibilityHidden(true)
              Text(row.title)
                .font(WidgetFont.text(14))
                .lineLimit(1)
            }
            .frame(height: Self.lineHeight, alignment: .leading)
          }
        }
        Spacer(minLength: 0)
        HStack(spacing: 6) {
          Image(systemName: "plus")
            .font(.system(size: 11, weight: .medium))
            .accessibilityHidden(true)
          Text(layout.hiddenRemainingCount > 0 ? "메모 · 외 \(layout.hiddenRemainingCount)개" : "메모")
            .font(WidgetFont.text(13))
            .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .frame(height: Self.lineHeight, alignment: .leading)
      }
      .padding(.horizontal, 2)
      .padding(.vertical, 4)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// 아직 안 한 할 일. 끝낸 것은 잠금화면에 올리지 않는다.
    private var pending: [TodayEntry.Row] {
      if case .todos(let rows) = content { rows.filter { !$0.isDone } } else { [] }
    }

    /// 할 일 줄 대신 쓰는 안내 글. 보일 할 일이 있으면 nil.
    private var note: String? {
      switch content {
      case .storeUnavailable: "저장소를 열지 못했어요"
      case .todos(let rows):
        if rows.isEmpty { "오늘 할 일 없음" } else if pending.isEmpty { "모두 완료" } else { nil }
      }
    }
  }
#endif
