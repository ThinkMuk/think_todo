import ThinkTodoCore

/// 미루기 대상 날짜. 지난 날짜의 할 일은 오늘 기준으로 옮기고(밀린 일이 또 밀린 일로 남지 않게),
/// 오늘·앞날의 할 일은 지금처럼 그 날짜의 다음 날로 옮긴다.
struct PostponePlan: Equatable {
  struct Quick: Equatable {
    let action: AppAction
    let date: CalendarDate
  }

  /// 아이콘 버튼으로 보일 빠른 미루기. 첫 항목이 행 스와이프·메뉴의 "미루기" 대상이다.
  let quick: [Quick]
  /// 날짜 고르기 화면이 처음 보여 줄 날짜.
  let pickerDefault: CalendarDate

  static func make(todoDate: CalendarDate, today: CalendarDate) -> PostponePlan {
    if todoDate < today {
      let tomorrow = today.adding(days: 1)
      return PostponePlan(
        quick: [Quick(action: .postponeToday, date: today), Quick(action: .postponeTomorrow, date: tomorrow)],
        pickerDefault: tomorrow)
    }
    let next = todoDate.adding(days: 1)
    return PostponePlan(quick: [Quick(action: .postponeTomorrow, date: next)], pickerDefault: next)
  }
}
