import Foundation
import ThinkTodoCore

/// 맥 사이드바가 보일 글과 링 값을 화면 없이 계산한다.
enum SidebarContent {
  /// 큰 날짜 숫자. 늘 두 자리다("02").
  static func bigDay(_ date: CalendarDate) -> String {
    String(format: "%02d", date.day)
  }

  /// 큰 날짜 옆의 요일: "수요일".
  static func weekday(_ date: CalendarDate) -> String {
    date.koreanText(.dateTime.weekday(.wide))
  }

  /// 큰 날짜 아래 줄: "2026년 12월".
  static func yearMonth(_ date: CalendarDate) -> String {
    date.koreanText(.dateTime.year().month())
  }

  /// 주 카테고리 상자의 제목. 보이는 주가 오늘이 든 주면 "이번 주 카테고리", 다른 주면 그 주 첫날로 "12월 6일 주 카테고리".
  /// 주를 아직 모르면(비어 있으면) 이번 주로 둔다.
  static func categoriesTitle(weekDays: [CalendarDate], today: CalendarDate) -> String {
    guard let first = weekDays.first, !weekDays.contains(today) else { return "이번 주 카테고리" }
    return "\(first.koreanText(.dateTime.month().day())) 주 카테고리"
  }

  /// 진행 링에 그릴 오늘의 진행. 달력 칸(`TodoService.monthProgress`)과 같은 규칙이라, 끝낸 것만 카테고리 색 조각이 되고
  /// 조각은 카테고리 순서를 따르며 미분류가 맨 뒤다. 할 일이 없으면 nil(빈 고리).
  static func ringProgress(of snapshot: DaySnapshot) -> DayProgress? {
    guard snapshot.totalCount > 0 else { return nil }
    let segments = snapshot.groups.compactMap { group -> DayProgress.Segment? in
      let done = group.todos.filter(\.isDone).count
      return done > 0 ? DayProgress.Segment(colorHex: group.category?.color, done: done) : nil
    }
    return DayProgress(total: snapshot.totalCount, segments: segments)
  }
}
