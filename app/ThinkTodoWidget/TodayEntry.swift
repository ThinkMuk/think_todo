import Foundation
import ThinkTodoCore

/// 위젯이 한 시점에 그리는 내용.
///
/// 이 파일은 Foundation과 ThinkTodoCore만 쓰는 순수 계산이라 앱 테스트 타깃도 같은 파일을 함께 컴파일해 테스트한다.
/// 그래서 WidgetKit과 `SharedStoreLocation`을 부르지 않는다(`TimelineEntry` 채택과 저장소 열기는 `TodayWidget.swift`에 있다).
struct TodayEntry: Equatable, Sendable {
  struct Row: Equatable, Sendable, Identifiable {
    let id: UUID
    let title: String
    let isDone: Bool
    /// 카테고리 색(`#RRGGBB`). 미분류는 `nil`.
    let colorHex: String?
  }

  enum Content: Equatable, Sendable {
    /// 오늘 할 일. 비어 있을 수 있다.
    case todos([Row])
    /// 앱 그룹 컨테이너를 얻지 못했거나 저장소를 열 수 없다.
    case storeUnavailable
  }

  /// 이 항목이 맞는 시각. 위젯은 이 시각의 "오늘"을 그린다.
  let date: Date
  let content: Content
}

extension TodayEntry.Row {
  /// 그날 할 일 전부를 줄로 만든다(루틴 후보는 할 일이 아니므로 뺀다). 줄마다 그 할 일이 속한 카테고리 색을 달고, 미분류는 `nil`이다.
  /// 아직 안 한 것이 먼저, 끝낸 것이 뒤다. 각각 `DaySnapshot`의 순서(카테고리 순, 미분류는 맨 뒤)를 그대로 지킨다.
  /// 줄이 모자란 위젯에서 끝낸 할 일이 남은 할 일을 밀어내지 않게 하려는 것이다.
  static func rows(from snapshot: DaySnapshot) -> [TodayEntry.Row] {
    let all = snapshot.groups.flatMap { group in
      group.todos.map {
        TodayEntry.Row(id: $0.id, title: $0.title, isDone: $0.isDone, colorHex: group.category?.color)
      }
    }
    return all.filter { !$0.isDone } + all.filter(\.isDone)
  }
}

/// 위젯이 그릴 수 있는 줄 수에 맞춰 보일 줄과 "외 n개"를 정한다.
struct TodayLayout: Equatable {
  let visible: [TodayEntry.Row]
  /// 못 보이는 할 일 수. 0이 아니면 "외 n개" 줄이 하나 더 필요하다.
  let hiddenCount: Int

  /// - Parameter capacity: 그릴 수 있는 줄 수. "외 n개" 줄도 한 줄을 쓴다.
  ///   다 들어가면 전부 보이고, 모자라면 마지막 한 줄을 "외 n개"에 내준다.
  init(rows: [TodayEntry.Row], capacity: Int) {
    if rows.count <= capacity {
      visible = rows
      hiddenCount = 0
    } else {
      let shown = max(capacity - 1, 0)
      visible = Array(rows.prefix(shown))
      hiddenCount = rows.count - shown
    }
  }
}

enum TodayTimeline {
  /// `now` 다음에 오는 자정(= `now`가 속한 날의 끝). 날짜가 바뀌면 "오늘"이 바뀌므로 위젯은 이때 새로 그려야 한다.
  /// `now`가 정확히 자정이면 그 다음 자정이다.
  static func nextMidnight(after now: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Date {
    calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(24 * 60 * 60)
  }

  /// 타임라인에 넣을 항목 둘: 지금의 오늘 항목, 그리고 다음 자정에 바뀌어 보일 내일 항목.
  /// WidgetKit은 갱신(`.after`)을 늦출 수 있다. 자정 항목이 있으면 갱신이 늦어도 날짜가 바뀐 시각에 어제 목록이 남지 않는다.
  static func entries(
    now: Date, today: TodayEntry.Content, tomorrow: TodayEntry.Content,
    calendar: Calendar = Calendar(identifier: .gregorian)
  ) -> [TodayEntry] {
    [
      TodayEntry(date: now, content: today),
      TodayEntry(date: nextMidnight(after: now, calendar: calendar), content: tomorrow),
    ]
  }

  /// 항목 둘이 보여 줄 날짜: 지금의 오늘과 다음 자정의 내일(같은 달력의 시간대 기준).
  static func days(
    now: Date, calendar: Calendar = Calendar(identifier: .gregorian)
  ) -> (today: CalendarDate, tomorrow: CalendarDate) {
    (
      CalendarDate.today(in: calendar.timeZone, now: now),
      CalendarDate.today(in: calendar.timeZone, now: nextMidnight(after: now, calendar: calendar))
    )
  }

  /// 타임라인을 새로 받을 시각: 항목 둘이 다 지난 뒤인 그다음 자정.
  static func reloadDate(after now: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> Date {
    nextMidnight(after: nextMidnight(after: now, calendar: calendar), calendar: calendar)
  }
}

enum TodoToggle {
  /// 체크 버튼이 정한 목표 상태(`target`)와 지금 저장된 상태(`todos`에서 찾은 살아 있는 할 일)가 다를 때만 `toggleDone`을 부른다.
  /// 이미 목표 상태면 쓰지 않는다(두 번 눌렀거나 위젯 화면이 낡은 경우). 없거나 지워진 할 일도 쓰지 않는다.
  static func shouldToggle(_ id: UUID, to target: Bool, in todos: [Todo]) -> Bool {
    guard let todo = todos.first(where: { $0.id == id && $0.deletedAt == nil }) else { return false }
    return todo.isDone != target
  }
}
