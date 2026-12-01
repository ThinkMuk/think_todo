import SwiftUI
import ThinkTodoCore

/// 월 달력: 날짜마다 `CalendarDayCell`(진행 링 + 날짜 + 아래 `완료/전체`)을 그린다. 날짜를 누르면 `onSelect`로 알리기만 한다(화면은 닫히지 않는다).
/// 높이는 내용만큼이다. 읽기는 `AppScreens`가 하므로 이 뷰는 읽지 않는다.
struct MonthView: View {
  @Bindable var model: MonthViewModel
  /// 고른 날. 칸에 선택 면을 깐다.
  let selected: CalendarDate
  /// 오늘. 숫자를 포인트 색(highlight)으로 그린다.
  let today: CalendarDate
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
            Color.clear.frame(height: Self.cellVariant.preferredHeight)
          }
        }
      }
    }
    .padding(.horizontal, DesignTokens.Space.xs)
    .frame(maxWidth: .infinity)
    .alert(
      "문제가 생겼어요",
      isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
    ) {
      Button("확인", role: .cancel) {}
    } message: {
      Text(model.errorMessage ?? "")
    }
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
      .frame(height: Self.cellVariant.preferredHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText(date, progress))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }

  private func accessibilityText(_ date: CalendarDate, _ progress: DayProgress?) -> String {
    let day = date.koreanText(.dateTime.month().day().weekday(.wide))
    guard let progress else { return day }
    return "\(day), \(progress.total)개 중 \(progress.done)개 완료"
  }
}
