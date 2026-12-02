import SwiftUI
import ThinkTodoCore

/// 월 달력: 날짜마다 `CalendarDayCell`(진행 링 + 날짜 + 아래 `완료/전체`)을 그린다. 날짜를 누르면 `onSelect`로 알리기만 한다(화면은 닫히지 않는다).
/// 높이는 내용만큼이다. 읽기는 `AppScreens`가 하므로 이 뷰는 읽지 않는다.
/// 오류 알림은 이 뷰가 아니라 쓰는 쪽(`CalendarScreen`)이 띄운다(iOS에서는 목록 행 안이라 스크롤로 사라지면 알림이 안 뜰 수 있다).
struct MonthView: View {
  @Bindable var model: MonthViewModel
  /// 고른 날. 칸에 선택 면을 깐다.
  let selected: CalendarDate
  /// 오늘. 숫자를 포인트 색(highlight)으로 그린다.
  let today: CalendarDate
  /// 날짜 칸 높이. 기본은 시안(`ratioBelow`)의 선호 높이 54이고, 맥 사이드바는 좁은 자리에 맞춰 줄여 쓴다.
  var cellHeight: CGFloat = CalendarDayCell.Variant.ratioBelow.preferredHeight
  let onSelect: (CalendarDate) -> Void

  private static let weekdayNames = ["일", "월", "화", "수", "목", "금", "토"]
  private static let cellVariant = CalendarDayCell.Variant.ratioBelow
  private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

  var body: some View {
    VStack(spacing: DesignTokens.Space.xxs) {
      header
      LazyVGrid(columns: columns, spacing: 0) {
        ForEach(Self.weekdayNames, id: \.self) { name in
          Text(name)
            .font(DesignTokens.Typography.micro)
            .foregroundStyle(DesignTokens.Palette.textMuted)
            .frame(maxWidth: .infinity)
        }
      }
      LazyVGrid(columns: columns, spacing: 0) {
        ForEach(Array(model.cells.enumerated()), id: \.offset) { _, date in
          if let date {
            dayCell(date)
          } else {
            Color.clear.frame(height: cellHeight)
          }
        }
      }
    }
    .padding(.horizontal, DesignTokens.Space.xs)
    .frame(maxWidth: .infinity)
  }

  private var header: some View {
    HStack(spacing: 0) {
      IconButton(systemName: "chevron.left", accessibilityLabel: "이전 달") {
        Task { await model.moveMonth(by: -1) }
      }
      Spacer(minLength: 0)
      Button { Task { await model.goToThisMonth() } } label: {
        Text("\(String(model.year))년 \(model.month)월")
          .font(DesignTokens.Typography.heading)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .frame(minHeight: DesignTokens.Size.hitTarget)
          .padding(.horizontal, DesignTokens.Space.sm)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("이번 달로")
      Spacer(minLength: 0)
      IconButton(systemName: "chevron.right", accessibilityLabel: "다음 달") {
        Task { await model.moveMonth(by: 1) }
      }
    }
  }

  private func dayCell(_ date: CalendarDate) -> some View {
    let progress = model.progress(on: date)
    let isSelected = date == selected
    return Button {
      onSelect(date)
    } label: {
      CalendarDayCell(
        day: date.day, progress: progress, variant: Self.cellVariant, isToday: date == today,
        isSelected: isSelected
      )
      .frame(height: cellHeight)
      .contentShape(Rectangle())
      // 맥: 고르지 않은 날에 포인터가 올라오면 선택 면(안쪽 2)과 같은 자리에 옅은 면이 뜬다.
      .hoverHighlight(isEnabled: !isSelected, horizontal: 2, vertical: 2)
    }
    .buttonStyle(.plain)
    // 칸 안의 `CalendarDayCell`도 접근성 요소를 하나로 묶지만, 바깥 버튼이 `.ignore`로 다시 묶어 이 레이블과 특성만 읽힌다.
    // `.ignore` 뒤에는 버튼 특성이 빠질 수 있어 명시한다.
    // 맥은 이 `.ignore`가 `Button`의 누르기(AXPress)를 지워 쓰지 않는다. 이름과 특성은 아래에서 그대로 단다.
    #if !os(macOS)
      .accessibilityElement(children: .ignore)
    #endif
    .accessibilityLabel(accessibilityText(date, progress))
    .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
  }

  private func accessibilityText(_ date: CalendarDate, _ progress: DayProgress?) -> String {
    let day = date.koreanText(.dateTime.month().day().weekday(.wide))
    guard let progress else { return day }
    return "\(day), \(progress.total)개 중 \(progress.done)개 완료"
  }
}
