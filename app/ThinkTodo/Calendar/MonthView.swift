import SwiftUI
import ThinkTodoCore

/// 월 달력: 할 일이 있는 날은 숫자 둘레에 진행 링을 그린다. 날짜를 누르면 `onSelect`로 알리기만 한다(화면은 닫히지 않는다).
/// 높이는 내용만큼이다. 읽기는 `AppScreens`가 하므로 이 뷰는 읽지 않는다.
struct MonthView: View {
  @Bindable var model: MonthViewModel
  /// 고른 날. 숫자 뒤에 옅은 원을 깐다.
  let selected: CalendarDate
  /// 오늘. 숫자를 굵은 포인트 색으로 그린다.
  let today: CalendarDate
  let onSelect: (CalendarDate) -> Void

  private static let weekdayNames = ["일", "월", "화", "수", "목", "금", "토"]
  /// 작은 화면(667pt)의 6주 달에서도 달력 아래 목록이 3줄 이상 보이도록 칸을 이 높이로 붙여 둔다(줄 간격 없음).
  private static let cellHeight: CGFloat = 40
  /// 날짜 숫자와 링을 담는 정사각형 한 변.
  private static let ringSize: CGFloat = 36
  private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

  var body: some View {
    VStack(spacing: 4) {
      header
      LazyVGrid(columns: columns, spacing: 0) {
        ForEach(Self.weekdayNames, id: \.self) { name in
          Text(name)
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
        }
      }
      LazyVGrid(columns: columns, spacing: 0) {
        ForEach(Array(model.cells.enumerated()), id: \.offset) { _, date in
          if let date {
            dayCell(date)
          } else {
            Color.clear.frame(height: Self.cellHeight)
          }
        }
      }
    }
    .padding(.horizontal, DesignTokens.Space.xs)
    .frame(maxWidth: .infinity)
    .alert(
      "확인해 주세요",
      isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
    ) {
      Button("확인", role: .cancel) {}
    } message: {
      Text(model.errorMessage ?? "")
    }
  }

  private var header: some View {
    HStack {
      Button { Task { await model.moveMonth(by: -1) } } label: { Image(systemName: "chevron.left") }
        .accessibilityLabel("이전 달")
      Spacer()
      Button { Task { await model.goToThisMonth() } } label: {
        Text("\(String(model.year))년 \(model.month)월").font(.headline)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("이번 달로")
      Spacer()
      Button { Task { await model.moveMonth(by: 1) } } label: { Image(systemName: "chevron.right") }
        .accessibilityLabel("다음 달")
    }
    .padding(.horizontal, DesignTokens.Space.md)
    .padding(.vertical, 4)
  }

  private func dayCell(_ date: CalendarDate) -> some View {
    let progress = model.progress(on: date)
    let isToday = date == today
    return Button {
      onSelect(date)
    } label: {
      ZStack {
        if date == selected {
          // 링 안쪽에 맞춰 깔아 링의 트랙과 겹쳐 진해지지 않게 한다.
          Circle().fill(DesignTokens.Palette.selectedFill).padding(3)
        }
        if let progress {
          ProgressRing(progress: progress)
        }
        Text("\(date.day)")
          .font(.body)
          .foregroundStyle(isToday ? DesignTokens.Palette.highlight : Color.primary)
          .fontWeight(isToday ? .bold : .regular)
      }
      .frame(width: Self.ringSize, height: Self.ringSize)
      .frame(maxWidth: .infinity, minHeight: Self.cellHeight)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(accessibilityText(date, progress))
  }

  private func accessibilityText(_ date: CalendarDate, _ progress: DayProgress?) -> String {
    let day = date.koreanText(.dateTime.month().day().weekday(.wide))
    guard let progress else { return day }
    return "\(day), \(progress.total)개 중 \(progress.done)개 완료"
  }
}
