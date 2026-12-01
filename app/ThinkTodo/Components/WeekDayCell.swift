import SwiftUI
import ThinkTodoCore

/// 주간 띠의 하루 칸. 요일, 날짜 숫자, 그날 할 일 수만큼의 눈금(끝낸 것이 앞, `brandBright` / 남은 것 `line`).
/// 오늘 날짜 숫자는 `highlight`, 고른 날은 `raised` 면과 아래 `brandBright` 밑줄 2pt. 누르면 그날을 고른다.
/// 눈금이 칸에 다 안 들어가면 마지막 자리에 "+"를 그린다(`WeekTicks`).
struct WeekDayCell: View {
  private let date: CalendarDate
  private let total: Int
  private let done: Int
  private let isToday: Bool
  private let isPicked: Bool
  private let forcedHover: Bool
  private let action: () -> Void

  /// 고른 날 밑줄 굵기.
  private static var underlineWidth: CGFloat { 2 }

  init(
    date: CalendarDate, total: Int, done: Int, isToday: Bool, isPicked: Bool, forcedHover: Bool = false,
    action: @escaping () -> Void
  ) {
    self.date = date
    self.total = total
    self.done = done
    self.isToday = isToday
    self.isPicked = isPicked
    self.forcedHover = forcedHover
    self.action = action
  }

  /// 읽어 주는 이름. "12월 1일 화요일".
  static func accessibilityName(for date: CalendarDate) -> String {
    date.koreanText(.dateTime.month().day().weekday(.wide))
  }

  /// 읽어 주는 값. "7개 중 2개 완료" / "할 일 없음", 오늘이면 앞에 "오늘, ".
  static func accessibilityValue(total: Int, done: Int, isToday: Bool) -> String {
    let progress = total > 0 ? "\(total)개 중 \(min(max(done, 0), total))개 완료" : "할 일 없음"
    return isToday ? "오늘, \(progress)" : progress
  }

  var body: some View {
    Button(action: action) {
      VStack(spacing: DesignTokens.Space.xxs) {
        Text(date.koreanText(.dateTime.weekday(.narrow)))
          .font(DesignTokens.Typography.micro)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
        Text("\(date.day)")
          .font(DesignTokens.Typography.leadStrong)
          .monospacedDigit()
          .foregroundStyle(isToday ? DesignTokens.Palette.highlight : DesignTokens.Palette.textPrimary)
        ticks
      }
      .padding(.vertical, DesignTokens.Space.xs)
      .frame(maxWidth: .infinity)
      .background {
        if isPicked {
          RoundedRectangle(cornerRadius: DesignTokens.Radius.control).fill(DesignTokens.Palette.raised)
        }
      }
      .overlay(alignment: .bottom) {
        if isPicked {
          Capsule()
            .fill(DesignTokens.Palette.brandBright)
            .frame(height: Self.underlineWidth)
            .padding(.horizontal, DesignTokens.Space.sm)
        }
      }
      .hoverHighlight(isEnabled: !isPicked, forced: forcedHover && !isPicked)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Self.accessibilityName(for: date))
    .accessibilityValue(Self.accessibilityValue(total: total, done: done, isToday: isToday))
    .accessibilityAddTraits(isPicked ? .isSelected : [])
  }

  /// 눈금 줄. 할 일이 없어도 높이는 같아 칸마다 키가 어긋나지 않는다.
  private var ticks: some View {
    let ticks = WeekTicks.make(total: total, done: done)
    return HStack(spacing: DesignTokens.Space.xxs / 2) {
      ForEach(Array(ticks.marks.enumerated()), id: \.offset) { _, isDone in
        Capsule()
          .fill(isDone ? DesignTokens.Palette.brandBright : DesignTokens.Palette.line)
          .frame(width: DesignTokens.Space.xxs, height: DesignTokens.Space.sm)
      }
      if ticks.overflow {
        Text("+")
          .font(DesignTokens.Typography.micro)
          .foregroundStyle(DesignTokens.Palette.textMuted)
      }
    }
    .frame(height: DesignTokens.Space.sm)
    .padding(.bottom, DesignTokens.Space.xxs)
    .accessibilityHidden(true)
  }
}

#Preview("주간 띠 칸") {
  HStack(spacing: 0) {
    WeekDayCell(date: CalendarDate(year: 2026, month: 11, day: 29), total: 0, done: 0, isToday: false, isPicked: false) {}
    WeekDayCell(date: CalendarDate(year: 2026, month: 11, day: 30), total: 5, done: 3, isToday: false, isPicked: false) {}
    WeekDayCell(date: CalendarDate(year: 2026, month: 12, day: 1), total: 7, done: 2, isToday: true, isPicked: true) {}
    WeekDayCell(date: CalendarDate(year: 2026, month: 12, day: 2), total: 11, done: 4, isToday: false, isPicked: false) {}
  }
  .frame(width: 420)
  .padding(DesignTokens.Space.md)
  .background(DesignTokens.Palette.surface)
}
