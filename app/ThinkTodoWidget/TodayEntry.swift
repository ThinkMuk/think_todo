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
  /// 그날 할 일 전부를 줄로 만든다(루틴 후보는 할 일이 아니므로 뺀다).
  /// 아직 안 한 것이 먼저, 끝낸 것이 뒤다. 각각 `DaySnapshot`의 순서(카테고리 순, 미분류는 맨 뒤)를 그대로 지킨다.
  /// 줄이 모자란 위젯에서 끝낸 할 일이 남은 할 일을 밀어내지 않게 하려는 것이다.
  static func rows(from snapshot: DaySnapshot) -> [TodayEntry.Row] {
    let all = snapshot.groups.flatMap(\.todos)
    return (all.filter { !$0.isDone } + all.filter(\.isDone))
      .map { TodayEntry.Row(id: $0.id, title: $0.title, isDone: $0.isDone) }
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
}
