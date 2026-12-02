import ThinkTodoCore

/// 미루기 대상 날짜. 지난 날짜의 할 일은 오늘 기준으로 옮기고(밀린 일이 또 밀린 일로 남지 않게),
/// 오늘·앞날의 할 일은 지금처럼 그 날짜의 다음 날로 옮긴다.
struct PostponePlan: Equatable {
  struct Quick: Equatable {
    let action: AppAction
    let date: CalendarDate
  }

  /// 날짜 고르기 화면(맥)의 빠른 선택 한 칸: 윗줄 이름, 아랫줄 "12/3 목", 누르면 고르는 날짜.
  struct Shortcut: Equatable {
    let title: String
    let date: CalendarDate
    /// 아랫줄 글자("12/3 목"). 월·일에 0을 채우지 않는다.
    let caption: String
  }

  /// 아이콘 버튼으로 보일 빠른 미루기. 첫 항목이 행 스와이프·메뉴의 "미루기" 대상이다.
  let quick: [Quick]
  /// 날짜 고르기 화면이 처음 보여 줄 날짜.
  let pickerDefault: CalendarDate
  /// 날짜 고르기 화면의 빠른 선택 셋. 기준일 = max(오늘, 원래 날짜)보다 뒤이고 서로 다른 날이다(원래 날짜와도 겹치지 않는다).
  let shortcuts: [Shortcut]

  static func make(todoDate: CalendarDate, today: CalendarDate) -> PostponePlan {
    if todoDate < today {
      let tomorrow = today.adding(days: 1)
      return PostponePlan(
        quick: [Quick(action: .postponeToday, date: today), Quick(action: .postponeTomorrow, date: tomorrow)],
        pickerDefault: tomorrow, shortcuts: makeShortcuts(todoDate: todoDate, today: today))
    }
    let next = todoDate.adding(days: 1)
    return PostponePlan(
      quick: [Quick(action: .postponeTomorrow, date: next)], pickerDefault: next,
      shortcuts: makeShortcuts(todoDate: todoDate, today: today))
  }

  /// 빠른 선택: 기준일 + 1, 기준일 + 2, 기준일 뒤의 첫 월요일(기준일이 월요일이면 7일 뒤).
  /// 월요일이 앞의 둘과 같은 날이면(기준일이 토·일요일) 그 다음 주 월요일로 민다.
  /// 이름은 기준일이 오늘일 때("내일", "모레", "다음 주 월요일")와 앞날일 때("다음 날", "이틀 뒤", "다음 월요일")가 다르다.
  private static func makeShortcuts(todoDate: CalendarDate, today: CalendarDate) -> [Shortcut] {
    let base = max(today, todoDate)
    let isToday = base == today
    let daysToMonday = base.isoWeekday == 1 ? 7 : 8 - base.isoWeekday
    let monday = daysToMonday <= 2 ? daysToMonday + 7 : daysToMonday
    return [
      (isToday ? "내일" : "다음 날", 1),
      (isToday ? "모레" : "이틀 뒤", 2),
      (isToday ? "다음 주 월요일" : "다음 월요일", monday),
    ].map { title, days in
      let date = base.adding(days: days)
      let weekday = weekdayNames[date.isoWeekday - 1]
      return Shortcut(title: title, date: date, caption: "\(date.month)/\(date.day) \(weekday)")
    }
  }

  /// 월요일부터("12/3 목" 글자용).
  private static let weekdayNames = ["월", "화", "수", "목", "금", "토", "일"]
}
