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
  /// 칸 모양. 기본은 시안 B(`ratioBelow`). 미루기 날짜 고르기는 `dateOnly`(링과 날짜 숫자만)를 쓰고, 그때는 칸이 키보드 초점에서 빠진다
  /// (칸 묶음을 쓰는 쪽이 초점 하나로 다룬다).
  var variant: CalendarDayCell.Variant = .ratioBelow
  /// 고를 수 있는 날인가. 아니면 흐리게 그리고 누르기를 무시한다. 기본은 모든 날.
  var isEnabled: (CalendarDate) -> Bool = { _ in true }
  /// 원래 날짜(미루기 날짜 고르기): 링 자리에 점선 원을 그리고 고를 수 없다(`isEnabled`보다 앞선다). 기본 nil.
  var origin: CalendarDate?
  /// 이 달 앞으로는 ‹로 넘기지 않는다(‹ 꺼짐). 달만 본다. 기본 nil(제한 없음).
  var earliestMonth: CalendarDate?
  /// 날짜 칸 묶음을 키보드 초점 하나로 다루는 쪽(미루기 날짜 고르기)이 넘기는 연결. 기본 nil(아무것도 달지 않는다).
  var keyboard: MonthGridKeyboard?
  let onSelect: (CalendarDate) -> Void

  private static let weekdayNames = ["일", "월", "화", "수", "목", "금", "토"]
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
      .monthGridKeyboard(keyboard)
    }
    .padding(.horizontal, DesignTokens.Space.xs)
    .frame(maxWidth: .infinity)
  }

  private var header: some View {
    HStack(spacing: 0) {
      IconButton(systemName: "chevron.left", accessibilityLabel: "이전 달") {
        Task { await model.moveMonth(by: -1) }
      }
      .disabled(!Self.canMoveToPreviousMonth(year: model.year, month: model.month, earliestMonth: earliestMonth))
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
    let availability = availability(of: date)
    let isSelectable = availability == .normal
    return Button {
      // 고를 수 없는 날(오늘 이전, 원래 날짜)은 눌러도 알리지 않는다.
      if isSelectable { onSelect(date) }
    } label: {
      CalendarDayCell(
        day: date.day, progress: progress, variant: variant, isToday: date == today,
        isSelected: isSelected, availability: availability
      )
      .frame(height: cellHeight)
      .contentShape(Rectangle())
      // 맥: 고르지 않은 날에 포인터가 올라오면 선택 면(안쪽 2)과 같은 자리에 옅은 면이 뜬다. 고를 수 없는 날에는 뜨지 않는다.
      .hoverHighlight(isEnabled: !isSelected && isSelectable, horizontal: 2, vertical: 2)
      .overlay { focusRing(isOn: keyboard?.ringDate == date) }
    }
    .buttonStyle(.plain)
    .removedFromFocus(if: variant == .dateOnly)
    // 칸 안의 `CalendarDayCell`도 접근성 요소를 하나로 묶지만, 바깥 버튼이 `.ignore`로 다시 묶어 이 레이블과 특성만 읽힌다.
    // `.ignore` 뒤에는 버튼 특성이 빠질 수 있어 명시한다.
    // 맥은 이 `.ignore`가 `Button`의 누르기(AXPress)를 지워 쓰지 않는다. 이름과 특성은 아래에서 그대로 단다.
    #if !os(macOS)
      .accessibilityElement(children: .ignore)
    #endif
    .accessibilityLabel(
      variant == .dateOnly
        ? CalendarDayCell.dateOnlyAccessibilityName(
          dateText: date.koreanText(.dateTime.month().day()), isToday: date == today, availability: availability,
          isSelected: isSelected)
        : accessibilityText(date, progress)
    )
    // 고를 수 없는 날은 누를 수 없으므로 버튼 특성을 달지 않는다.
    .accessibilityAddTraits(
      !isSelectable ? [] : isSelected ? [.isButton, .isSelected] : .isButton)
  }

  /// 키보드 초점 고리: 선택 면(안쪽 2)과 같은 자리에 brandBright 테두리. 추가 줄의 초점 테두리와 같은 굵기다(설계 6.4).
  @ViewBuilder
  private func focusRing(isOn: Bool) -> some View {
    if isOn {
      RoundedRectangle(cornerRadius: DesignTokens.Radius.control)
        .strokeBorder(DesignTokens.Palette.brandBright, lineWidth: QuickAddField<EmptyView>.focusBorderWidth)
        .padding(2)
        .allowsHitTesting(false)
    }
  }

  /// 칸의 고를 수 있음: 원래 날짜가 가장 앞서고, 그 밖에 `isEnabled`가 거짓이면 고를 수 없다.
  private func availability(of date: CalendarDate) -> CalendarDayCell.Availability {
    if date == origin { return .origin }
    return isEnabled(date) ? .normal : .disabled
  }

  /// ‹(이전 달)를 누를 수 있는가. 보이는 달이 `earliestMonth`의 달(또는 그 앞)이면 못 간다. 날은 보지 않는다.
  static func canMoveToPreviousMonth(year: Int, month: Int, earliestMonth: CalendarDate?) -> Bool {
    guard let earliestMonth else { return true }
    return (year, month) > (earliestMonth.year, earliestMonth.month)
  }

  private func accessibilityText(_ date: CalendarDate, _ progress: DayProgress?) -> String {
    let day = date.koreanText(.dateTime.month().day().weekday(.wide))
    guard let progress else { return day }
    return "\(day), \(progress.total)개 중 \(progress.done)개 완료"
  }
}

/// 날짜 칸 묶음을 키보드 초점 하나로 다루는 연결(미루기 날짜 고르기가 쓴다). 칸마다 Tab이 서지 않고 묶음이 한 번만 선다.
struct MonthGridKeyboard {
  /// 묶음이 키보드 초점인가. 쓰는 쪽이 `@FocusState`로 들고 있다가 열릴 때 켠다.
  var isFocused: FocusState<Bool>.Binding
  /// 초점 고리를 그릴 날. 묶음에 초점이 없으면 nil(고리를 그리지 않는다).
  var ringDate: CalendarDate?
  /// 묶음에 초점이 있을 때 눌린 키(화살표, Page, Home, Return).
  var onKeyPress: (KeyPress) -> KeyPress.Result
}

extension View {
  /// 날짜 칸 묶음에 초점 하나와 키 처리를 단다. `keyboard`가 nil이면 아무것도 바꾸지 않는다.
  /// 초점 고리는 칸마다 그리므로 시스템 초점 고리는 끈다.
  @ViewBuilder
  fileprivate func monthGridKeyboard(_ keyboard: MonthGridKeyboard?) -> some View {
    if let keyboard {
      focusable()
        .focused(keyboard.isFocused)
        .focusEffectDisabled()
        .onKeyPress(phases: [.down, .repeat], action: keyboard.onKeyPress)
    } else {
      self
    }
  }

  /// `condition`이면 키보드 초점(Tab)에서 뺀다. 날짜 칸 묶음을 초점 하나로 다룰 때 칸마다 Tab이 서지 않게 한다.
  /// 아닐 때는 아무것도 바꾸지 않는다(`focusable(true)`를 달면 기존 버튼의 초점 동작이 달라질 수 있다).
  @ViewBuilder
  fileprivate func removedFromFocus(if condition: Bool) -> some View {
    if condition {
      focusable(false)
    } else {
      self
    }
  }
}
