import AppIntents
import SwiftUI
import ThinkTodoCore
import WidgetKit

private typealias Palette = DesignTokens.Palette

/// 위젯 글꼴. 홈 화면 위젯은 칸 크기가 정해져 있어 고정 크기를 쓰고, 굵기는 보통과 중간만 쓴다.
private enum WidgetFont {
  static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .system(size: size, weight: weight)
  }

  static func number(_ size: CGFloat) -> Font {
    .system(size: size, weight: .regular, design: .rounded)
  }
}

/// 크기별 화면. 홈 화면 두 크기는 앱 색(다크 고정, canvas 바탕)으로 그리고, 잠금화면 두 크기는 시스템이 단색으로 그리므로 색 토큰을 쓰지 않는다.
/// 설정(`TodayWidget`)이 기본 여백을 끄므로 홈 화면 두 크기는 안쪽 여백 16을 여기서 직접 준다.
struct TodayWidgetView: View {
  @Environment(\.widgetFamily) private var family

  let entry: TodayEntry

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
    case .systemMedium:
      TodayMediumView(entry: entry)
        .padding(DesignTokens.Space.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, DesignTokens.colorScheme)
        .containerBackground(Palette.canvas, for: .widget)
    default:
      // 소형. 누르면 앱이 열리는 기본 동작만 쓴다(`widgetURL`을 달지 않는다).
      TodaySmallView(entry: entry)
        .padding(DesignTokens.Space.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, DesignTokens.colorScheme)
        .containerBackground(Palette.canvas, for: .widget)
    }
  }
}

// MARK: - 소형

/// 위에 "오늘"과 날짜, 가운데 링(남은 개수), 아래 한 줄. 목록도 체크도 없고 누르면 앱이 열린다.
private struct TodaySmallView: View {
  /// 링 지름. 안쪽 높이가 116인 작은 화면(SE급)에서도 위아래 한 줄과 함께 들어간다(16+78+16).
  private static let ringSize: CGFloat = 78

  let entry: TodayEntry

  private var progress: TodayProgress? {
    if case .todos(let rows) = entry.content { TodayProgress(rows: rows) } else { nil }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack(alignment: .firstTextBaseline) {
        Text("오늘")
          .font(WidgetFont.text(13, .medium))
          .foregroundStyle(Palette.textPrimary)
        Spacer(minLength: 0)
        Text(TodayDateText.short(entry.date))
          .font(WidgetFont.text(12))
          .foregroundStyle(Palette.textMuted)
      }
      .frame(height: 16)
      Spacer(minLength: 0)
      TodayRing(progress: progress, diameter: Self.ringSize)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(progress?.accessibilityLabel ?? "저장소를 열지 못했어요")
      Spacer(minLength: 0)
      Text(caption)
        .font(WidgetFont.text(12))
        .foregroundStyle(Palette.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(height: 16)
        // 링의 말과 같은 내용이라 따로 읽지 않는다.
        .accessibilityHidden(true)
    }
  }

  private var caption: String {
    guard let progress else { return "불러오지 못했어요" }
    if progress.isEmpty { return "할 일을 적어 보세요" }
    if progress.isAllDone { return "모두 완료" }
    return "\(progress.remaining)개 남음"
  }
}

/// 단색 링 하나. 가운데는 남은 개수(다 하면 체크, 비면 플러스). `progress`가 nil이면 저장소를 못 연 것이라 트랙만 그린다.
/// 두께는 지름의 7.5%. 숫자는 지름에 비례하는 고정 크기 글자다.
private struct TodayRing: View {
  let progress: TodayProgress?
  let diameter: CGFloat

  private var lineWidth: CGFloat { diameter * 0.075 }

  var body: some View {
    ZStack {
      Circle()
        .inset(by: lineWidth / 2)
        .stroke(trackColor, lineWidth: lineWidth)
      if let progress, progress.fraction > 0, !progress.isAllDone {
        Circle()
          .inset(by: lineWidth / 2)
          .trim(from: 0, to: progress.fraction)
          .stroke(Palette.done, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
          .rotationEffect(.degrees(-90))
      }
      center
    }
    .frame(width: diameter, height: diameter)
  }

  private var trackColor: Color {
    progress?.isAllDone == true ? Palette.done : Palette.raised
  }

  @ViewBuilder
  private var center: some View {
    if let progress {
      if progress.isAllDone {
        RingGlyph.check
          .stroke(Palette.done, style: StrokeStyle(lineWidth: diameter * 2.4 / 78, lineCap: .round, lineJoin: .round))
      } else if progress.isEmpty {
        RingGlyph.plus
          .stroke(Palette.textSecondary, style: StrokeStyle(lineWidth: diameter * 2 / 78, lineCap: .round))
      } else {
        Text("\(progress.remaining)")
          .font(WidgetFont.number(diameter * 30 / 78))
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.5)
          .foregroundStyle(Palette.textPrimary)
          .frame(width: diameter * 0.6)
          // 수치로는 가운데지만 눈에는 위로 떠 보여서 지름의 2%만큼 내린다(78 지름에서 약 1.5pt).
          .offset(y: diameter * 0.02)
      }
    }
  }
}

/// 링 안에 그리는 체크와 플러스. 좌표는 78 한 변의 정사각형 기준이고 그린 크기에 맞춰 늘고 준다.
private enum RingGlyph {
  static let check = Glyph { s in
    var path = Path()
    path.move(to: CGPoint(x: 28 * s, y: 40 * s))
    path.addLine(to: CGPoint(x: 36 * s, y: 48 * s))
    path.addLine(to: CGPoint(x: 51 * s, y: 31 * s))
    return path
  }

  static let plus = Glyph { s in
    var path = Path()
    path.move(to: CGPoint(x: 39 * s, y: 30 * s))
    path.addLine(to: CGPoint(x: 39 * s, y: 48 * s))
    path.move(to: CGPoint(x: 30 * s, y: 39 * s))
    path.addLine(to: CGPoint(x: 48 * s, y: 39 * s))
    return path
  }

  struct Glyph: Shape {
    let build: @Sendable (_ scale: CGFloat) -> Path

    func path(in rect: CGRect) -> Path {
      build(min(rect.width, rect.height) / 78)
    }
  }
}

// MARK: - 중형

/// 머리(오늘, 남은 개수, 완료/전체), 조각 막대, 두 줄(체크 가능), 맨 아래 메모 줄. 높이가 모자라면 줄 높이를 24까지 줄여 두 줄을 지키고,
/// 남는 높이는 막대 아래, 줄 사이, 캡슐 위에 고르게 나눈다(`TodayMediumMetrics`). 다 했을 때, 비었을 때, 저장소를 못 열었을 때도
/// 같은 틀에 한 줄 안내만 바꿔 넣고 같은 배치를 쓴다.
private struct TodayMediumView: View {
  let entry: TodayEntry

  var body: some View {
    switch entry.content {
    case .storeUnavailable:
      card(rows: [], progress: TodayProgress(rows: []), message: "저장소를 열지 못했어요")
    case .todos(let rows):
      let progress = TodayProgress(rows: rows)
      card(
        rows: rows, progress: progress,
        message: progress.isEmpty || progress.isAllDone ? progress.summaryText : nil)
    }
  }

  private func card(rows: [TodayEntry.Row], progress: TodayProgress, message: String?) -> some View {
    let layout = TodayLayout(rows: rows, capacity: message == nil ? 2 : 0)
    return GeometryReader { proxy in
      let count = message == nil ? layout.visible.count : 1
      let metrics = TodayMediumMetrics(rowCount: count, height: proxy.size.height)
      VStack(alignment: .leading, spacing: 0) {
        header(progress)
        TodaySegmentBar(
          segments: TodaySegments(rows: rows), label: progress.isEmpty ? "" : progress.accessibilityLabel
        )
        .padding(.top, TodayMediumMetrics.barTop)
        if let message {
          Text(message)
            .font(WidgetFont.text(15))
            .foregroundStyle(Palette.textSecondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: metrics.rowHeight)
            .padding(.top, metrics.gaps[0])
        } else {
          ForEach(Array(layout.visible.enumerated()), id: \.element.id) { index, row in
            TodayRowView(
              row: row, height: metrics.rowHeight,
              moreText: index == layout.visible.count - 1 && layout.hiddenRemainingCount > 0
                ? "외 \(layout.hiddenRemainingCount)개" : nil
            )
            .padding(.top, metrics.gaps[index])
          }
        }
        // 마지막 간격. 점 아래 소수 높이가 남으면 여기서 흡수해 캡슐이 아래에 붙는다.
        Spacer(minLength: metrics.gaps[count])
        TodayMemoCapsule()
      }
      .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
    }
  }

  private func header(_ progress: TodayProgress) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 4) {
      Text("오늘")
        .font(WidgetFont.text(13, .medium))
        .foregroundStyle(Palette.textPrimary)
      if progress.remaining > 0 {
        Text("\(progress.remaining)개 남음")
          .font(WidgetFont.text(13))
          .foregroundStyle(Palette.textSecondary)
      }
      Spacer(minLength: 0)
      if !progress.isEmpty {
        Text(progress.ratioText)
          .font(WidgetFont.text(12))
          .monospacedDigit()
          .foregroundStyle(Palette.textMuted)
      }
    }
    .frame(height: TodayMediumMetrics.headerHeight)
    // "오늘", "n개 남음", "완료/전체"를 따로 읽지 않고 한 번에 읽는다.
    .accessibilityElement(children: .combine)
  }
}

/// 할 일마다 한 조각(그 카테고리 색), 끝낸 것은 진하게 남은 것은 흐리게. 12개를 넘으면 비율 막대 하나다.
private struct TodaySegmentBar: View {
  private static let remainingOpacity = 0.32

  let segments: TodaySegments
  let label: String

  var body: some View {
    Group {
      if let pieces = segments.pieces {
        HStack(spacing: 3) {
          ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
            RoundedRectangle(cornerRadius: 2)
              .fill(DesignTokens.categoryMarkColor(forHex: piece.colorHex, on: DesignTokens.Palette.Hex.canvas))
              .opacity(piece.isDone ? 1 : Self.remainingOpacity)
          }
        }
      } else {
        GeometryReader { proxy in
          ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(Palette.raised)
            RoundedRectangle(cornerRadius: 2)
              .fill(Palette.done)
              .frame(width: proxy.size.width * segments.fraction)
          }
        }
      }
    }
    .frame(height: TodayMediumMetrics.barHeight)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(label)
    // 할 일이 없어 레이블이 비면 읽을 것이 없다. 이름 없는 요소로 남지 않게 숨긴다.
    .accessibilityHidden(label.isEmpty)
  }
}

private struct TodayRowView: View {
  /// 체크 원의 지름.
  private static let checkSize: CGFloat = 16
  /// 체크 원과 제목 사이.
  private static let gap: CGFloat = 10

  let row: TodayEntry.Row
  /// 줄 높이. 체크 버튼은 이 높이 전체를 누를 수 있다.
  let height: CGFloat
  /// 줄 오른쪽 끝의 "외 n개". 마지막 보이는 줄에만 붙는다.
  let moreText: String?

  /// 위젯 바탕(canvas) 위에서 3:1이 되게 보정한 카테고리 색. 미분류는 `Palette.uncategorized`.
  private var markColor: Color {
    DesignTokens.categoryMarkColor(forHex: row.colorHex, on: DesignTokens.Palette.Hex.canvas)
  }

  var body: some View {
    HStack(spacing: 0) {
      Button(intent: ToggleTodoIntent(todoID: row.id, isDone: !row.isDone)) {
        check
          .frame(width: Self.checkSize + Self.gap, height: height, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      // 제목을 붙여 읽는다(아래 제목 글자는 숨긴다). 앱의 체크와 같은 말을 쓴다.
      .accessibilityLabel("\(row.title), \(row.isDone ? "완료 취소" : "완료로 표시")")
      Text(row.title)
        .font(WidgetFont.text(15))
        .lineLimit(1)
        .strikethrough(row.isDone)
        .foregroundStyle(row.isDone ? Palette.textMuted : Palette.textPrimary)
        .accessibilityHidden(true)
      if let moreText {
        Spacer(minLength: 8)
        Text(moreText)
          .font(WidgetFont.text(12))
          .foregroundStyle(Palette.textMuted)
          .fixedSize()
      }
    }
    .frame(height: height)
  }

  /// 안 한 것: 카테고리 색 테두리 원(1.5). 끝낸 것: 같은 색으로 채운 원과 canvas 색 체크.
  private var check: some View {
    ZStack {
      if row.isDone {
        Circle().fill(markColor)
        Image(systemName: "checkmark")
          .font(.system(size: 8.5, weight: .medium))
          .foregroundStyle(Palette.canvas)
      } else {
        Circle().strokeBorder(markColor, lineWidth: 1.5)
      }
    }
    .frame(width: Self.checkSize, height: Self.checkSize)
  }
}

/// 앱 입력 줄처럼 보이는 메모 줄. 누르면 앱이 열려 빠른 메모가 뜬다(`thinktodo://add`).
private struct TodayMemoCapsule: View {
  var body: some View {
    Link(destination: TodayLink.add) {
      HStack(spacing: DesignTokens.Space.xs) {
        Circle()
          .fill(Palette.uncategorized)
          .frame(width: 8, height: 8)
        Text("할 일 메모")
          .font(WidgetFont.text(14))
          .foregroundStyle(Palette.textMuted)
          .lineLimit(1)
        Spacer(minLength: 0)
        Circle()
          .fill(Palette.brand)
          .frame(width: 22, height: 22)
          .overlay {
            Image(systemName: "plus")
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(Palette.onBrand)
          }
      }
      // 오른쪽은 22 원이 32 높이 안에서 위·아래와 같은 5로 앉는다.
      .padding(.leading, DesignTokens.Space.sm)
      .padding(.trailing, 5)
      .frame(height: TodayMediumMetrics.capsuleHeight)
      .background(Capsule().fill(Palette.surface))
      .overlay(Capsule().strokeBorder(Palette.line, lineWidth: 1))
    }
    .accessibilityLabel("할 일 메모")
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
