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

/// 오늘 할 일 전체의 진행. 링, 가운데 남은 개수, `완료/전체`, 잠금화면 문구가 모두 이 값에서 나온다.
/// 목록에 안 보이는 줄도 센다.
struct TodayProgress: Equatable {
  let total: Int
  let done: Int
  /// 완료한 줄을 카테고리 색별로 센 것. `rows`의 순서에서 같은 색이 이어진 줄을 한 구간으로 묶는다.
  /// `Row.rows(from:)`의 끝낸 줄은 `DaySnapshot` 순서(카테고리 순, 미분류 맨 뒤)라 앱 달력의 링과 같은 구간이 된다.
  private let segments: [DayProgress.Segment]

  init(rows: [TodayEntry.Row]) {
    total = rows.count
    var segments: [DayProgress.Segment] = []
    for row in rows where row.isDone {
      if let last = segments.last, last.colorHex == row.colorHex {
        segments[segments.count - 1] = DayProgress.Segment(colorHex: last.colorHex, done: last.done + 1)
      } else {
        segments.append(DayProgress.Segment(colorHex: row.colorHex, done: 1))
      }
    }
    self.segments = segments
    done = segments.reduce(0) { $0 + $1.done }
  }

  /// 안 한 할 일 수. 링 가운데에 쓴다.
  var remaining: Int { total - done }
  var isEmpty: Bool { total == 0 }
  /// 할 일이 있고 전부 끝냈다.
  var isAllDone: Bool { total > 0 && done == total }

  /// 링에 그릴 진행. 할 일이 없으면 nil(트랙만 그린다).
  var dayProgress: DayProgress? { total > 0 ? DayProgress(total: total, segments: segments) : nil }

  /// 링을 채울 비율(0...1). 잠금화면 링이 쓴다.
  var fraction: Double { total > 0 ? Double(done) / Double(total) : 0 }

  /// 링 아래 작은 글자.
  var ratioText: String { "\(done)/\(total)" }

  /// 링을 한 요소로 읽을 때의 말. 보이는 개수와 같은 값이다.
  var accessibilityLabel: String {
    isEmpty ? "오늘 할 일이 없어요" : "오늘 \(total)개 중 \(done)개 완료"
  }

  /// 잠금화면 직사각형 첫 줄.
  var summaryText: String {
    if isEmpty { return "오늘 할 일이 없어요" }
    if isAllDone { return "오늘 할 일을 다 했어요" }
    return "오늘 \(remaining)개 남음"
  }
}

/// 목록 영역 높이에 맞춰 보일 줄을 정한다. 줄은 통째로만 보이고(잘리지 않는다), 못 보이는 줄이 있으면 마지막 줄을 흐리게 그린다.
struct TodayLayout: Equatable {
  let visible: [TodayEntry.Row]
  /// 못 보이는 할 일 수. 0이 아니면 화면은 마지막 보이는 줄을 아래로 갈수록 흐리게 하고, 접근성으로 "외 n개"를 읽는다.
  let hiddenCount: Int

  /// 마지막 보이는 줄을 흐리게 그려야 하는가.
  var fadesLastRow: Bool { hiddenCount > 0 && !visible.isEmpty }

  /// 접근성으로 읽는 "외 n개". 못 보이는 줄이 없으면 nil.
  var hiddenAccessibilityText: String? { hiddenCount > 0 ? "외 \(hiddenCount)개" : nil }

  /// - Parameter capacity: 통째로 들어가는 줄 수. 다 들어가면 전부 보이고, 모자라면 앞에서 `capacity`줄만 보인다.
  init(rows: [TodayEntry.Row], capacity: Int) {
    let shown = min(max(capacity, 0), rows.count)
    visible = Array(rows.prefix(shown))
    hiddenCount = rows.count - shown
  }

  /// 높이 `height`에 줄 높이 `rowHeight`, 줄 사이 `spacing`인 줄이 통째로 몇 개 들어가는가. 높이가 모자라면 0.
  static func capacity(height: CGFloat, rowHeight: CGFloat, spacing: CGFloat) -> Int {
    guard height > 0, rowHeight > 0 else { return 0 }
    // 나눗셈 오차로 딱 맞는 높이가 한 줄 모자라게 나오지 않게 아주 작은 값을 더한다.
    return max(0, Int(((height + spacing) / (rowHeight + spacing) + 0.001).rounded(.down)))
  }

  /// `capacity`줄이 높이 `height`를 빈틈없이 채우는 줄 높이. 줄이 넘칠 때 아래에 남는 자투리 없이 마지막 줄이 영역 끝에서 흐려지게 한다.
  /// 줄이 없거나 높이가 쓸 수 없으면 `rowHeight`를 그대로 돌려준다. 결과는 `rowHeight`보다 작아지지 않는다.
  static func fittedRowHeight(height: CGFloat, capacity: Int, rowHeight: CGFloat, spacing: CGFloat) -> CGFloat {
    guard capacity > 0, height > 0 else { return rowHeight }
    return max(rowHeight, (height - CGFloat(capacity - 1) * spacing) / CGFloat(capacity))
  }
}

/// 잠금화면 위젯이 앱을 여는 주소. 앱의 `AppDeepLink`가 받는 `thinktodo://add`와 같아야 한다(테스트가 맞는지 본다).
enum TodayLink {
  static let add = URL(string: "thinktodo://add")!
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
