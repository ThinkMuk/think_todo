#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 사이드바의 작은 달력. 오늘은 `highlight`로 채운 원, 고른 날이 든 주는 한 줄 알약(`raised`), 고른 날은 `brandBright` 테두리.
  /// 할 일이 있는 날은 숫자 아래 점(다 끝냈으면 `brandBright`, 남았으면 `textMuted`). 날짜를 누르면 그날을 고른다.
  /// 보이는 달은 고른 날을 따라가지 않고 ‹ ›로만 넘긴다(`MonthViewModel`의 규칙).
  struct MiniMonthView: View {
    let model: MonthViewModel
    let today: CalendarDate
    let picked: CalendarDate
    let onPick: (CalendarDate) -> Void
    /// 요일 머리글이 시작하는 요일. 칸(`model.cells`)은 일요일 시작으로 놓이므로 머리글만 월요일로 바꾸면 어긋난다(칸도 같이 바꿔야 한다).
    var start: WeekStart = .sunday

    /// 날짜 원과 점 크기.
    private static let dayCircle: CGFloat = 26
    private static let dot: CGFloat = 4

    var body: some View {
      VStack(spacing: DesignTokens.Space.xs) {
        header
        weekdayRow
        ForEach(weeks.indices, id: \.self) { index in
          weekRow(weeks[index])
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel("작은 달력")
    }

    private var header: some View {
      HStack(spacing: DesignTokens.Space.xxs) {
        Text("\(String(model.year))년 \(model.month)월")
          .font(DesignTokens.Typography.label)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        monthButton(systemName: "chevron.left", label: "이전 달", delta: -1)
        monthButton(systemName: "chevron.right", label: "다음 달", delta: 1)
      }
    }

    private func monthButton(systemName: String, label: String, delta: Int) -> some View {
      Button {
        Task { await model.moveMonth(by: delta) }
      } label: {
        Image(systemName: systemName)
          .font(DesignTokens.Typography.micro)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
          .frame(width: DesignTokens.Size.controlCompact, height: DesignTokens.Size.controlCompact)
          .hoverHighlight(Circle())
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(label)
    }

    private var weekdayRow: some View {
      HStack(spacing: 0) {
        ForEach(WeekRange.weekdayNames(start: start), id: \.self) { name in
          Text(name)
            .font(DesignTokens.Typography.micro)
            .foregroundStyle(DesignTokens.Palette.textMuted)
            .frame(maxWidth: .infinity)
        }
      }
      .accessibilityHidden(true)
    }

    /// 일곱 칸씩 끊은 주. 마지막 주는 빈 칸으로 채워 칸 폭이 어긋나지 않게 한다.
    private var weeks: [[CalendarDate?]] {
      let cells = model.cells
      return stride(from: 0, to: cells.count, by: 7).map { start in
        let week = Array(cells[start..<min(start + 7, cells.count)])
        return week + Array(repeating: nil, count: 7 - week.count)
      }
    }

    private func weekRow(_ week: [CalendarDate?]) -> some View {
      HStack(spacing: 0) {
        ForEach(week.indices, id: \.self) { index in
          if let date = week[index] {
            dayCell(date)
          } else {
            Color.clear.frame(maxWidth: .infinity, minHeight: Self.dayCircle)
          }
        }
      }
      .padding(.vertical, DesignTokens.Space.xxs / 2)
      .background {
        if week.contains(picked) {
          Capsule().fill(DesignTokens.Palette.raised)
        }
      }
    }

    private func dayCell(_ date: CalendarDate) -> some View {
      let isToday = date == today
      let isPicked = date == picked
      let progress = model.progress(on: date)
      return Button {
        onPick(date)
      } label: {
        VStack(spacing: DesignTokens.Space.xxs / 2) {
          Text("\(date.day)")
            .font(DesignTokens.Typography.caption)
            .monospacedDigit()
            .foregroundStyle(isToday ? DesignTokens.Palette.onHighlight : DesignTokens.Palette.textPrimary)
            .frame(width: Self.dayCircle, height: Self.dayCircle)
            .background {
              if isToday { Circle().fill(DesignTokens.Palette.highlight) }
            }
            .overlay {
              if isPicked { Circle().strokeBorder(DesignTokens.Palette.brandBright, lineWidth: 1.5) }
            }
          Circle()
            .fill(dotColor(progress))
            .frame(width: Self.dot, height: Self.dot)
        }
        .frame(maxWidth: .infinity)
        .hoverHighlight(isEnabled: !isPicked, radius: Self.dayCircle / 2)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(MacText.fullDay(date))
      .accessibilityValue(Self.accessibilityValue(total: progress?.total ?? 0, done: progress?.done ?? 0, isToday: isToday))
      .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    /// 읽어 주는 값. "7개 중 2개 완료" / "할 일 없음", 오늘이면 앞에 "오늘, ".
    private static func accessibilityValue(total: Int, done: Int, isToday: Bool) -> String {
      let progress = total > 0 ? "\(total)개 중 \(min(max(done, 0), total))개 완료" : "할 일 없음"
      return isToday ? "오늘, \(progress)" : progress
    }

    /// 할 일이 없으면 점도 없다(투명). 있으면 다 끝냈는지로 색을 정한다.
    private func dotColor(_ progress: DayProgress?) -> Color {
      guard let progress, progress.total > 0 else { return .clear }
      return progress.done >= progress.total ? DesignTokens.Palette.brandBright : DesignTokens.Palette.textMuted
    }
  }
#endif
