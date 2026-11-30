import Foundation
import ThinkTodoCore

/// 저장소 내용에서 날짜별 요약과 남은 할 일 제목을 뽑는다. 하루 화면과 같은 `DaySnapshot`을 쓰므로
/// 삭제된 것, 루틴 후보, 완료한 것은 코어 규칙대로 빠지고 순서도 화면과 같다.
enum DailySummaryCollector {
  typealias Collected = (
    summaries: [CalendarDate: (done: Int, total: Int)], titles: [CalendarDate: [String]]
  )

  /// `from`부터 `days`일. 할 일이 하나도 없는 날(후보만 있는 날 포함)은 `summaries`에 넣지 않는다.
  /// `titles`는 모든 날에 있고, 남은 할 일이 없으면 빈 배열이다.
  static func collect(from start: CalendarDate, days: Int, all: ChangeSet) -> Collected {
    var summaries: [CalendarDate: (done: Int, total: Int)] = [:]
    var titles: [CalendarDate: [String]] = [:]
    for offset in 0..<max(days, 0) {
      let date = start.adding(days: offset)
      let snapshot = DaySnapshot.make(
        date: date, categories: all.categories, todos: all.todos, routines: all.routines,
        skips: all.routineSkips)
      if snapshot.totalCount > 0 {
        summaries[date] = (done: snapshot.doneCount, total: snapshot.totalCount)
      }
      titles[date] = snapshot.groups.flatMap(\.todos).filter { !$0.isDone }.map(\.title)
    }
    return (summaries, titles)
  }
}
