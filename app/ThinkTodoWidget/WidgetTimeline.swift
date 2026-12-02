import Foundation
import ThinkTodoCore

/// 위젯 타임라인의 항목 시각과 항목마다 보일 날. 항목은 지금, 고른 날이 살아 있다면 그 만료 시각, 다음 자정이다.
///
/// 이 파일은 Foundation과 ThinkTodoCore만 쓰는 순수 계산이라 앱 테스트 타깃도 같은 파일을 함께 컴파일해 테스트한다(`WidgetTimelineTests`).
extension TodayTimeline {
  /// 타임라인 항목 하나가 맞는 시각과 그때의 날들.
  struct Slot: Equatable, Sendable {
    let date: Date
    /// 그 시각의 오늘.
    let today: CalendarDate
    /// 그 시각에 목록이 보이는 날. 고른 날이 이미 만료됐거나 없으면 오늘이다.
    let selected: CalendarDate
  }

  /// 연·월 하나(진행을 읽을 달).
  struct MonthKey: Hashable, Comparable, Sendable {
    let year: Int
    let month: Int

    static func < (lhs: MonthKey, rhs: MonthKey) -> Bool {
      (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
  }

  /// 항목 시각: 지금, 고른 날의 만료 시각(지금과 다음 자정 사이일 때만), 다음 자정. 늘 엄격히 늘어난다.
  /// 만료 시각이 자정과 같으면 한 번만 넣는다. 만료 때 오늘 목록으로 돌아오고, 자정에 날이 바뀐다.
  /// WidgetKit이 갱신을 늦춰도 이 시각에 맞춰 화면이 바뀌게 항목으로 미리 넣는다.
  static func entryDates(
    now: Date, selectionExpiry: Date?, calendar: Calendar = Calendar(identifier: .gregorian)
  ) -> [Date] {
    let midnight = nextMidnight(after: now, calendar: calendar)
    var dates = [now]
    if let selectionExpiry, selectionExpiry > now, selectionExpiry < midnight {
      dates.append(selectionExpiry)
    }
    dates.append(midnight)
    return dates
  }

  /// 항목마다의 오늘과 목록 날. 이미 만료됐거나 이번 달 밖인 고른 날은 없는 것으로 본다(만료 시각 항목도 만들지 않는다).
  static func slots(
    now: Date, stored: SelectedDay.Stored?, calendar: Calendar = Calendar(identifier: .gregorian)
  ) -> [Slot] {
    let liveExpiry = stored.flatMap { record in
      SelectedDay.isLive(record, at: now, calendar: calendar) ? SelectedDay.expiry(of: record, calendar: calendar) : nil
    }
    return entryDates(now: now, selectionExpiry: liveExpiry, calendar: calendar).map { date in
      Slot(
        date: date,
        today: CalendarDate.today(in: calendar.timeZone, now: date),
        selected: SelectedDay.effectiveDay(stored: stored, now: date, calendar: calendar))
    }
  }

  /// 항목들이 보여 줄 날들(오늘과 고른 날). 겹치는 날은 한 번만, 오름차순이다. 이 날들의 할 일을 읽는다.
  static func daysToLoad(_ slots: [Slot]) -> [CalendarDate] {
    Set(slots.flatMap { [$0.today, $0.selected] }).sorted()
  }

  /// 항목들이 보여 줄 달들. 이 달들의 날짜별 진행을 읽는다(월말이면 다음 달도 든다).
  static func monthsToLoad(_ slots: [Slot]) -> [MonthKey] {
    Set(slots.map { MonthKey(year: $0.today.year, month: $0.today.month) }).sorted()
  }

  /// 읽어 둔 내용으로 항목을 만든다. 읽지 못한 날(저장소를 열지 못한 경우)은 `.storeUnavailable`이다.
  /// 항목의 진행은 그 항목의 오늘이 속한 달만 남긴다.
  static func entries(
    slots: [Slot], style: WidgetStyleKind, contents: [CalendarDate: TodayEntry.Content],
    progress: [CalendarDate: DayProgress]
  ) -> [TodayEntry] {
    slots.map { slot in
      TodayEntry(
        date: slot.date,
        content: contents[slot.today] ?? .storeUnavailable,
        today: slot.today,
        style: style,
        monthProgress: progress.filter { $0.key.year == slot.today.year && $0.key.month == slot.today.month },
        selectedDay: slot.selected,
        selectedContent: contents[slot.selected] ?? .storeUnavailable)
    }
  }
}
