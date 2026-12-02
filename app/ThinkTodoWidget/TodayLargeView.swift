import AppIntents
import SwiftUI
import ThinkTodoCore
import WidgetKit

/// 대형: 위에 월 달력, 아래에 고른 날(기본은 오늘)의 할 일 목록. 치수는 `WidgetMetrics.Large`(설계 3.1절)가 정한다.
///
/// 목록 줄 수는 위젯이 실제로 받은 높이에서 계산한다(`WidgetLayout.largeListLines`). 안쪽 322에서 6주 2줄, 5주 3줄, 4주 4줄이다.
/// 달력 날짜는 `SelectDayIntent` 단추이고, 목록 머리와 빈 곳은 그 날을 앱에서 여는 주소(`widgetURL`, 이 뷰를 쓰는 쪽이 단다)로 간다.
struct TodayLargeView: View {
  private typealias Metrics = WidgetMetrics.Large

  let entry: TodayEntry
  let theme: WidgetTheme

  var body: some View {
    let grid = MonthGrid(year: entry.today.year, month: entry.today.month)
    GeometryReader { proxy in
      let lines = WidgetLayout.largeListLines(availableHeight: proxy.size.height, weekCount: grid.weekCount)
      VStack(spacing: 0) {
        header
        WeekdayRow(theme: theme)
          .padding(.top, Metrics.headerGap)
        calendar(grid)
          .padding(.top, Metrics.weekdayGap)
        Rectangle()
          .fill(theme.divider)
          .frame(height: Metrics.dividerThickness)
          .padding(.vertical, Metrics.dividerGap)
        listHeader
        WidgetListSurface(theme: theme, fillsHeight: true) {
          VStack(spacing: 0) { listRows(lines: lines) }
        }
        .padding(.top, Metrics.todoHeaderGap)
      }
      .frame(width: proxy.size.width, height: proxy.size.height, alignment: .top)
    }
  }

  // MARK: 머리와 달력

  private var header: some View {
    HStack(spacing: 0) {
      Text(TodayDateText.monthTitle(entry.today))
        .font(WidgetFont.text(Metrics.monthTitleFontSize, .medium))
        .foregroundStyle(theme.textPrimary)
        .lineLimit(1)
      Spacer(minLength: 0)
      WidgetAddButton(theme: theme)
    }
    .frame(height: Metrics.headerHeight)
  }

  private func calendar(_ grid: MonthGrid) -> some View {
    VStack(spacing: 0) {
      ForEach(Array(grid.weeks.enumerated()), id: \.offset) { _, week in
        HStack(spacing: 0) {
          ForEach(Array(week.enumerated()), id: \.offset) { _, day in
            if let day {
              DayCell(
                day: day, progress: entry.monthProgress[day], isToday: day == entry.today,
                isSelected: day == entry.selectedDay, theme: theme)
            } else {
              Color.clear.frame(maxWidth: .infinity)
            }
          }
        }
        .frame(height: Metrics.weekRowHeight)
      }
    }
  }

  // MARK: 목록

  /// "오늘 · 12.2 수"와 오른쪽 "2/5". 누르면 앱이 그 날로 열린다.
  private var listHeader: some View {
    Link(destination: TodayLink.day(entry.selectedDay)) {
      HStack(spacing: 0) {
        Text(TodayDateText.listHeader(for: entry.selectedDay, today: entry.today))
          .font(WidgetFont.text(Metrics.listHeaderFontSize, .medium))
          .foregroundStyle(theme.textPrimary)
          .lineLimit(1)
        Spacer(minLength: 0)
        if let ratio = selectedProgress?.ratioText, selectedProgress?.isEmpty == false {
          Text(ratio)
            .font(WidgetFont.text(Metrics.listHeaderRatioFontSize))
            .monospacedDigit()
            .foregroundStyle(theme.textSecondary)
        }
      }
      .frame(height: Metrics.todoHeaderHeight)
    }
  }

  private var selectedProgress: TodayProgress? {
    if case .todos(let rows) = entry.selectedContent { TodayProgress(rows: rows) } else { nil }
  }

  /// 목록 줄. 줄은 통째로만 보이고, 넘치면 마지막 줄 자리가 "+n개 더"가 된다. 줄 수가 0이면 아무것도 그리지 않는다.
  @ViewBuilder
  private func listRows(lines: Int) -> some View {
    if lines > 0 {
      switch entry.selectedContent {
      case .storeUnavailable:
        WidgetNoteRow(text: "저장소를 열지 못했어요", height: Metrics.todoRowHeight, theme: theme)
      case .todos(let rows):
        if rows.isEmpty {
          WidgetNoteRow(
            text: entry.selectedDay == entry.today ? "오늘은 비어 있어요." : "이 날은 비어 있어요.",
            height: Metrics.todoRowHeight, theme: theme)
        } else {
          let slots = TodoListSlots(isDone: rows.map(\.isDone), lines: lines, more: .replacesLastLine)
          ForEach(Array(rows.prefix(slots.visibleCount))) { row in
            WidgetTodoRow(row: row, height: Metrics.todoRowHeight, theme: theme)
          }
          if slots.moreCount > 0 {
            WidgetMoreRow(count: slots.moreCount, height: Metrics.moreRowHeight, theme: theme)
          }
        }
      }
    }
  }
}

// MARK: - 요일 줄과 날짜 칸

/// 일요일부터 토요일까지의 요일 글자.
private struct WeekdayRow: View {
  private static let weekdays = ["일", "월", "화", "수", "목", "금", "토"]

  let theme: WidgetTheme

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Self.weekdays, id: \.self) { weekday in
        Text(weekday)
          .font(WidgetFont.text(WidgetMetrics.Large.weekdayFontSize))
          .foregroundStyle(theme.textMuted)
          .frame(maxWidth: .infinity)
      }
    }
    .frame(height: WidgetMetrics.Large.weekdayRowHeight)
    // 요일 글자는 날짜 칸이 읽는 말에 이미 들어 있다.
    .accessibilityHidden(true)
  }
}

/// 달력의 날짜 한 칸. 링(안에 날짜 숫자)과 그 아래 `완료/전체`. 할 일이 있는 날만 링과 `완료/전체`를 그리고, 없는 날은 숫자만이다.
/// 누르면 위젯이 보이는 날이 바뀐다(`SelectDayIntent`).
private struct DayCell: View {
  private typealias Metrics = WidgetMetrics.Large

  let day: CalendarDate
  let progress: DayProgress?
  let isToday: Bool
  let isSelected: Bool
  let theme: WidgetTheme

  /// 이 날 할 일이 있다(링을 그린다).
  private var drawn: DayProgress? {
    if let progress, progress.total > 0 { progress } else { nil }
  }

  var body: some View {
    Button(intent: SelectDayIntent(day: day)) {
      VStack(spacing: 0) {
        ZStack {
          if let drawn {
            WidgetRing(progress: drawn, lineWidth: Metrics.ringLineWidth, theme: theme)
          }
          Text("\(day.day)")
            .font(WidgetFont.text(Metrics.dayNumberFontSize, isToday ? .semibold : .regular))
            .foregroundStyle(isToday ? theme.today : theme.textPrimary)
          // 시스템 모드는 색이 없어 오늘을 숫자 밑 짧은 줄로도 구분한다.
          if isToday && theme.isSystem {
            Rectangle()
              .fill(Color.white)
              .frame(width: Metrics.todayMarkWidth, height: Metrics.todayMarkThickness)
              .offset(y: Metrics.todayMarkOffset)
          }
        }
        .frame(width: Metrics.ringSize, height: Metrics.ringSize)
        Text(drawn.map { "\($0.done)/\($0.total)" } ?? "")
          .font(WidgetFont.text(Metrics.dayRatioFontSize))
          .monospacedDigit()
          .foregroundStyle(theme.textSecondary)
          .lineLimit(1)
          .frame(height: Metrics.numberRowHeight)
          .padding(.top, Metrics.ringNumberGap)
      }
      .padding(.vertical, Metrics.cellVerticalInset)
      .frame(maxWidth: .infinity)
      .frame(height: Metrics.weekRowHeight)
      .background { selection }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(accessibilityText)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  /// 고른 날 뒤의 둥근 사각. 전체 색은 면, 시스템 모드는 선만(면 없음). 면과 선이 둘 다 있는 스타일도 있다(반투명풍).
  @ViewBuilder
  private var selection: some View {
    if isSelected {
      let shape = RoundedRectangle(cornerRadius: Metrics.selectedCornerRadius, style: .continuous)
      ZStack {
        if let fill = theme.selectedFill {
          shape.fill(fill)
        }
        if let stroke = theme.selectedStroke {
          shape.strokeBorder(stroke, lineWidth: theme.selectedStrokeWidth)
        }
      }
      .padding(.horizontal, Metrics.selectedHorizontalInset)
    }
  }

  private var accessibilityText: String {
    let date = TodayDateText.spoken(day)
    let prefix = isToday ? "오늘, \(date)" : date
    guard let drawn else { return "\(prefix), 할 일 없음" }
    return "\(prefix), 할 일 \(drawn.total)개 중 \(drawn.done)개 완료"
  }
}
