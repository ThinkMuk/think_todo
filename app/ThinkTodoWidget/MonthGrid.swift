import Foundation
import ThinkTodoCore

/// 위젯 대형의 달 격자. 일요일에 시작하는 주 배열이다(4, 5, 6주). 달 밖 칸은 `nil`이다.
///
/// 앱 달력(`MonthViewModel.cells`)과 같은 배치다. 그쪽은 `@MainActor` 뷰 모델이라 위젯이 쓸 수 없어 따로 계산하고,
/// 테스트(`MonthGridTests`)가 둘이 같은 칸 배치인지 맞춰 본다. 이 파일은 Foundation과 ThinkTodoCore만 쓴다.
struct MonthGrid: Equatable, Sendable {
  /// 정규화한 연·월(월이 1~12 밖이면 연을 넘겨 맞춘다).
  let year: Int
  let month: Int
  /// 일요일 시작 주들. 마지막 주의 뒤쪽 빈칸까지 채워 모든 주가 7칸이다.
  let weeks: [[CalendarDate?]]
  /// 1일의 요일. 일요일 0 … 토요일 6.
  let firstWeekday: Int
  let dayCount: Int

  var weekCount: Int { weeks.count }

  init(year: Int, month: Int) {
    let first = CalendarDate(year: year, month: month, day: 1)
    self.year = first.year
    self.month = first.month
    // 다음 달 1일의 전날이 이 달의 마지막 날이다(윤년 2월 포함).
    let nextFirst = CalendarDate(year: first.year, month: first.month + 1, day: 1)
    dayCount = nextFirst.adding(days: -1).day
    firstWeekday = first.isoWeekday % 7
    var cells: [CalendarDate?] = Array(repeating: nil, count: firstWeekday)
    cells += (1...dayCount).map { CalendarDate(year: first.year, month: first.month, day: $0) }
    while cells.count % 7 != 0 { cells.append(nil) }
    weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
  }

  /// 이 달의 날인지(다른 해의 같은 달은 아니다).
  func contains(_ date: CalendarDate) -> Bool {
    date.year == year && date.month == month
  }
}
