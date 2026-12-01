import AppIntents
import SwiftUI
import ThinkTodoCore
import WidgetKit

/// 크기별 화면. 홈 화면 두 크기는 앱 색(다크 고정, canvas 바탕)으로 그리고, 잠금화면 두 크기는 시스템이 단색으로 그리므로 색 토큰을 쓰지 않는다.
struct TodayWidgetView: View {
  @Environment(\.widgetFamily) private var family

  let entry: TodayEntry

  var body: some View {
    switch family {
    case .accessoryCircular:
      TodayCircularView(content: entry.content)
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        .widgetURL(TodayLink.add)
    case .accessoryRectangular:
      TodayRectangularView(content: entry.content)
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(TodayLink.add)
    case .systemMedium:
      TodayMediumView(content: entry.content)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, DesignTokens.colorScheme)
        .containerBackground(DesignTokens.Palette.canvas, for: .widget)
    default:
      // 소형. 누르면 앱이 열리는 기본 동작만 쓴다(`widgetURL`을 달지 않는다).
      TodaySmallView(content: entry.content)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, DesignTokens.colorScheme)
        .containerBackground(DesignTokens.Palette.canvas, for: .widget)
    }
  }
}

// MARK: - 소형

/// 큰 링 하나. 가운데에 남은 개수(다 하면 체크), 아래에 작은 `완료/전체`. 할 일이 없으면 트랙만 있는 링과 안내 글.
private struct TodaySmallView: View {
  let content: TodayEntry.Content

  var body: some View {
    switch content {
    case .storeUnavailable:
      TodayMessage(text: "저장소를 열지 못했어요")
    case .todos(let rows):
      let progress = TodayProgress(rows: rows)
      TodayRingBlock(progress: progress, emptyText: "오늘 할 일이 없어요")
    }
  }
}

// MARK: - 중형

/// 왼쪽에 링(가운데 남은 개수)과 `완료/전체`, 오른쪽에 오늘 할 일 목록. 할 일이 없으면 오른쪽에 안내 글.
private struct TodayMediumView: View {
  /// 왼쪽 링 칸의 폭.
  private static let ringColumnWidth: CGFloat = 96

  let content: TodayEntry.Content

  var body: some View {
    switch content {
    case .storeUnavailable:
      TodayMessage(text: "저장소를 열지 못했어요")
    case .todos(let rows):
      let progress = TodayProgress(rows: rows)
      HStack(spacing: DesignTokens.Space.md) {
        TodayRingBlock(progress: progress, emptyText: nil)
          .frame(width: Self.ringColumnWidth)
        if progress.isEmpty {
          TodayMessage(text: "오늘 할 일이 없어요")
        } else {
          TodayListView(rows: rows)
        }
      }
    }
  }
}

/// 링과 그 아래 글자(`완료/전체`, 없으면 `emptyText`)를 한 요소로 읽는 묶음.
private struct TodayRingBlock: View {
  let progress: TodayProgress
  /// 할 일이 없을 때 링 아래에 쓸 글. nil이면 아무것도 쓰지 않는다.
  let emptyText: String?

  var body: some View {
    VStack(spacing: DesignTokens.Space.xs) {
      TodayRing(progress: progress)
      if !progress.isEmpty {
        Text(progress.ratioText)
          .font(DesignTokens.Typography.label)
          .fontDesign(.rounded)
          .monospacedDigit()
          .lineLimit(1)
          .foregroundStyle(progress.isAllDone ? DesignTokens.Palette.done : DesignTokens.Palette.textSecondary)
      } else if let emptyText {
        Text(emptyText)
          .font(DesignTokens.Typography.caption)
          .lineLimit(2)
          .minimumScaleFactor(0.8)
          .multilineTextAlignment(.center)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(progress.accessibilityLabel)
  }
}

/// 앱 달력과 같은 링(`DayProgressRing`)에 남은 개수를 가운데에 둔다. 주어진 자리 안의 가장 큰 원이며 가운데 정렬이다.
private struct TodayRing: View {
  let progress: TodayProgress

  var body: some View {
    GeometryReader { proxy in
      let diameter = max(0, min(proxy.size.width, proxy.size.height))
      let lineWidth = max(3, diameter * 0.11)
      ZStack {
        DayProgressRing(progress: progress.dayProgress, lineWidth: lineWidth)
        center(diameter: diameter, lineWidth: lineWidth)
      }
      .frame(width: diameter, height: diameter)
      .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
    }
  }

  /// 가운데: 안 한 게 있으면 남은 개수, 다 했으면 체크, 할 일이 없으면 비운다.
  /// 링 지름에 묶인 고정 크기 글자다(앱 달력 칸의 링 안 숫자와 같은 예외).
  @ViewBuilder
  private func center(diameter: CGFloat, lineWidth: CGFloat) -> some View {
    if progress.isAllDone {
      Image(systemName: "checkmark")
        .font(.system(size: diameter * 0.36, weight: .bold))
        .foregroundStyle(DesignTokens.Palette.done)
    } else if !progress.isEmpty {
      Text("\(progress.remaining)")
        .font(.system(size: diameter * 0.46, weight: .bold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .frame(width: max(0, diameter - lineWidth * 2 - 4))
    }
  }
}

private struct TodayMessage: View {
  let text: String

  var body: some View {
    Text(text)
      .font(DesignTokens.Typography.label)
      .multilineTextAlignment(.center)
      .foregroundStyle(DesignTokens.Palette.textSecondary)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
  }
}

// MARK: - 중형 목록

/// 오늘 할 일 줄. 위젯은 스크롤이 안 되므로 주어진 높이에 통째로 들어가는 줄만 그리고, 더 있으면 마지막 줄을 아래로 갈수록 흐리게 한다.
/// 흐림이 "더 있음"을 알리고, 접근성으로는 "외 n개"가 읽힌다.
/// 넘칠 때는 줄 높이를 늘려 영역을 빈틈없이 채운다(자투리 없이 마지막 줄이 영역 끝에서 흐려진다). 안 넘치면 기본 높이로 세로 가운데에 놓는다.
private struct TodayListView: View {
  private static let rowSpacing: CGFloat = 2
  /// 마지막 줄이 가장 아래에서 남기는 진하기.
  private static let fadedOpacity = 0.12

  let rows: [TodayEntry.Row]

  /// 기본 줄 높이. 글자 크기 설정을 따른다.
  @ScaledMetric(relativeTo: .subheadline) private var rowHeight: CGFloat = 26

  var body: some View {
    GeometryReader { proxy in
      let capacity = TodayLayout.capacity(height: proxy.size.height, rowHeight: rowHeight, spacing: Self.rowSpacing)
      let layout = TodayLayout(rows: rows, capacity: capacity)
      let height =
        layout.hiddenCount > 0
        ? TodayLayout.fittedRowHeight(
          height: proxy.size.height, capacity: capacity, rowHeight: rowHeight, spacing: Self.rowSpacing)
        : rowHeight
      list(layout, rowHeight: height)
        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
    }
  }

  private func list(_ layout: TodayLayout, rowHeight: CGFloat) -> some View {
    VStack(alignment: .leading, spacing: Self.rowSpacing) {
      ForEach(layout.visible) { row in
        TodayRowView(row: row, height: rowHeight)
      }
    }
    .mask(alignment: .top) {
      fade(rowCount: layout.visible.count, rowHeight: rowHeight, fades: layout.fadesLastRow)
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("오늘 할 일")
    .accessibilityValue(layout.hiddenAccessibilityText ?? "")
  }

  /// 줄 묶음 전체를 덮는 마스크. 마지막 줄의 윗선까지 그대로, 그 아래로 갈수록 옅어진다(`fades`일 때만).
  private func fade(rowCount: Int, rowHeight: CGFloat, fades: Bool) -> some View {
    let count = CGFloat(max(rowCount, 1))
    let total = count * rowHeight + (count - 1) * Self.rowSpacing
    let lastTop = (count - 1) * (rowHeight + Self.rowSpacing) / total
    return LinearGradient(
      stops: [
        .init(color: .black, location: 0),
        .init(color: .black, location: fades ? lastTop : 1),
        .init(color: .black.opacity(fades ? Self.fadedOpacity : 1), location: 1),
      ],
      startPoint: .top, endPoint: .bottom)
  }
}

private struct TodayRowView: View {
  /// 체크 원의 지름. 앱(26)보다 작다.
  private static let checkSize: CGFloat = 20

  let row: TodayEntry.Row
  /// 줄 높이. 체크 버튼은 이 높이 전체를 누를 수 있다.
  let height: CGFloat

  /// 위젯 바탕(canvas) 위에서 3:1이 되게 보정한 카테고리 색. 미분류는 `Palette.uncategorized`.
  private var markColor: Color {
    DesignTokens.categoryMarkColor(forHex: row.colorHex, on: DesignTokens.Palette.Hex.canvas)
  }

  var body: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      Button(intent: ToggleTodoIntent(todoID: row.id, isDone: !row.isDone)) {
        check
          .frame(width: Self.checkSize + DesignTokens.Space.xs, height: height, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      // 제목을 붙여 읽는다(아래 제목 글자는 숨긴다). 앱의 체크와 같은 말을 쓴다.
      .accessibilityLabel("\(row.title), \(row.isDone ? "완료 취소" : "완료로 표시")")
      Text(row.title)
        .font(DesignTokens.Typography.label)
        .lineLimit(1)
        .strikethrough(row.isDone)
        .foregroundStyle(row.isDone ? DesignTokens.Palette.textMuted : DesignTokens.Palette.textPrimary)
        .accessibilityHidden(true)
    }
    .frame(height: height)
  }

  /// 미완료: 카테고리 색 2pt 원. 완료: 같은 색으로 채운 원 + canvas 색 체크.
  private var check: some View {
    ZStack {
      if row.isDone {
        Circle().fill(markColor)
        Image(systemName: "checkmark")
          .resizable()
          .scaledToFit()
          .fontWeight(.bold)
          .foregroundStyle(DesignTokens.Palette.canvas)
          .frame(width: Self.checkSize * 0.46, height: Self.checkSize * 0.46)
      } else {
        Circle().strokeBorder(markColor, lineWidth: 2)
      }
    }
    .frame(width: Self.checkSize, height: Self.checkSize)
  }
}

// MARK: - 잠금화면

/// 링과 가운데 남은 개수(다 하면 체크). 시스템이 단색으로 칠하므로 색 토큰 없이 기본 전경과 `widgetAccentable`만 쓴다.
/// 앱의 카테고리 그라디언트는 단색 변환에서 밝기 줄무늬가 되어 읽기 어려워 쓰지 않는다.
private struct TodayCircularView: View {
  let content: TodayEntry.Content

  var body: some View {
    switch content {
    case .storeUnavailable:
      Image(systemName: "exclamationmark.triangle")
        .font(.title3)
        .widgetAccentable()
        .accessibilityLabel("저장소를 열지 못했어요")
    case .todos(let rows):
      let progress = TodayProgress(rows: rows)
      GeometryReader { proxy in
        let diameter = max(0, min(proxy.size.width, proxy.size.height))
        let lineWidth = max(3, diameter * 0.1)
        ZStack {
          Circle().stroke(.primary.opacity(0.25), lineWidth: lineWidth)
          if progress.fraction > 0 {
            Circle()
              .trim(from: 0, to: progress.fraction)
              .stroke(.primary, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
              .rotationEffect(.degrees(-90))
              .widgetAccentable()
          }
          center(progress: progress, diameter: diameter)
        }
        .padding(lineWidth / 2)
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
        .font(.system(size: diameter * 0.34, weight: .bold))
        .widgetAccentable()
    } else if !progress.isEmpty {
      Text("\(progress.remaining)")
        .font(.system(size: diameter * 0.42, weight: .bold, design: .rounded))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .widgetAccentable()
        .frame(width: diameter * 0.6)
    }
  }
}

/// 첫 줄은 오늘 남은 개수, 둘째 줄은 "+ 할 일 추가". 누르면 앱이 열려 오늘 화면 입력창에 포커스가 간다(`widgetURL`).
private struct TodayRectangularView: View {
  let content: TodayEntry.Content

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(headline)
        .font(.headline)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .widgetAccentable()
      HStack(spacing: 4) {
        Image(systemName: "plus").accessibilityHidden(true)
        Text("할 일 추가")
      }
      .font(.subheadline)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private var headline: String {
    switch content {
    case .storeUnavailable: "저장소를 열지 못했어요"
    case .todos(let rows): TodayProgress(rows: rows).summaryText
    }
  }
}
