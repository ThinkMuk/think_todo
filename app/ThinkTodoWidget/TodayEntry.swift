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
  /// 오늘의 할 일(소형·중형·잠금화면이 그린다).
  let content: Content
  /// 이 시각의 오늘(위젯을 설정한 기기 시간대 기준).
  let today: CalendarDate
  /// 사용자가 고른 모양(대형·중형·소형).
  let style: WidgetStyleKind
  /// 이 달의 날짜별 진행(대형 달력의 링). 이 항목의 오늘이 속한 달만 담는다.
  let monthProgress: [CalendarDate: DayProgress]
  /// 대형 목록이 보이는 날. 고르지 않았거나 고른 지 오래됐으면 오늘이다(`SelectedDay`).
  let selectedDay: CalendarDate
  /// `selectedDay`의 할 일.
  let selectedContent: Content

  /// 대형이 아닌 곳(잠금화면, 미리보기)은 `today`와 `content`만 알면 되므로 나머지는 기본값이다.
  /// 고른 날을 주지 않으면 오늘을 고른 것으로 본다.
  init(
    date: Date, content: Content, today: CalendarDate? = nil, style: WidgetStyleKind = .standard,
    monthProgress: [CalendarDate: DayProgress] = [:], selectedDay: CalendarDate? = nil,
    selectedContent: Content? = nil
  ) {
    let resolvedToday = today ?? CalendarDate.today(now: date)
    self.date = date
    self.content = content
    self.today = resolvedToday
    self.style = style
    self.monthProgress = monthProgress
    self.selectedDay = selectedDay ?? resolvedToday
    self.selectedContent = selectedContent ?? content
  }
}

/// 위젯의 모양. 사용자가 위젯을 편집해 고른다(`WidgetStyle`이 이 값으로 바뀐다). 기본은 `standard`.
/// - `standard`: 앱과 같은 불투명 카드 면.
/// - `translucent`: 배경이 비치는 반투명풍 면.
enum WidgetStyleKind: Equatable, Sendable {
  case standard
  case translucent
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

/// 위젯에 보일 줄을 정한다. 줄은 통째로만 보이고(잘리지 않는다), 안 보이는 줄 가운데 아직 안 한 것을 센다("외 n개").
struct TodayLayout: Equatable {
  let visible: [TodayEntry.Row]
  /// 안 보이는 줄 가운데 아직 안 한 할 일 수. 끝낸 줄이 가려진 것은 세지 않는다(화면의 "n개 남음"과 같은 기준이다).
  let hiddenRemainingCount: Int

  /// - Parameter capacity: 들어가는 줄 수. 다 들어가면 전부 보이고, 모자라면 앞에서 `capacity`줄만 보인다.
  init(rows: [TodayEntry.Row], capacity: Int) {
    let shown = min(max(capacity, 0), rows.count)
    visible = Array(rows.prefix(shown))
    hiddenRemainingCount = rows.dropFirst(shown).filter { !$0.isDone }.count
  }
}

/// 중형 위젯의 세로 배치. 머리와 막대는 위에, 메모 캡슐은 아래에 붙이고, 그 사이에 줄과 간격을 놓는다.
/// 줄 높이는 28에서 시작해 높이가 모자라면 24까지 줄여 두 줄이 항상 들어가게 하고, 남는 높이는
/// 막대 아래, 줄 사이, 마지막 줄 아래 간격에 고르게 나눈다(간격끼리 차이가 1을 넘지 않는다).
struct TodayMediumMetrics: Equatable {
  static let headerHeight: CGFloat = 16
  /// 머리와 막대 사이(= `DesignTokens.Space.xs`).
  static let barTop: CGFloat = 8
  static let barHeight: CGFloat = 4
  static let capsuleHeight: CGFloat = 32
  static let maxRowHeight: CGFloat = 28
  static let minRowHeight: CGFloat = 24
  /// 간격 하나가 줄 높이를 줄이기 전에 지키는 최소 값. 시안은 막대 아래 6, 캡슐 위 4(합 10)라, 세 간격이면 3씩이다.
  static let minGap: CGFloat = 3

  /// 줄과 간격을 뺀 고정 높이: 머리, 막대(와 그 위 간격), 캡슐.
  static let fixedHeight = headerHeight + barTop + barHeight + capsuleHeight

  let rowHeight: CGFloat
  /// 줄 수 + 1개. 줄 i의 위 간격이 `gaps[i]`이고, 마지막이 마지막 줄과 캡슐 사이다. 점 단위 정수라 가장자리가 흐려지지 않는다.
  let gaps: [CGFloat]

  /// - Parameters:
  ///   - rowCount: 그릴 줄 수(안내 글 한 줄도 1줄). 1 미만이면 1로 본다.
  ///   - height: 위젯 안쪽(여백을 뺀) 높이.
  init(rowCount: Int, height: CGFloat) {
    let count = max(rowCount, 1)
    let slots = count + 1
    let free = height - Self.fixedHeight
    let fit = ((free - CGFloat(slots) * Self.minGap) / CGFloat(count)).rounded(.down)
    rowHeight = min(max(fit, Self.minRowHeight), Self.maxRowHeight)
    let spare = max(0, free - rowHeight * CGFloat(count)).rounded(.down)
    let base = (spare / CGFloat(slots)).rounded(.down)
    let extra = Int(spare - base * CGFloat(slots))
    gaps = (0..<slots).map { base + ($0 < extra ? 1 : 0) }
  }
}

/// 중형 위젯 머리 아래 막대. 할 일마다 한 조각(그 카테고리 색)이고 끝낸 조각이 앞에 온다.
/// 조각이 `maxPieces`를 넘으면 좁아서 읽히지 않으므로 비율 막대 하나로 줄인다.
struct TodaySegments: Equatable {
  struct Piece: Equatable {
    /// 카테고리 색(`#RRGGBB`). 미분류는 `nil`.
    let colorHex: String?
    let isDone: Bool
  }

  static let maxPieces = 12

  /// 조각으로 그릴 때의 조각들. 할 일이 없거나 `maxPieces`를 넘으면 nil(비율 막대로 그린다).
  let pieces: [Piece]?
  /// 비율 막대를 채울 비율(0...1). 할 일이 없으면 0.
  let fraction: Double

  init(rows: [TodayEntry.Row]) {
    let done = rows.filter(\.isDone)
    fraction = rows.isEmpty ? 0 : Double(done.count) / Double(rows.count)
    if rows.isEmpty || rows.count > Self.maxPieces {
      pieces = nil
    } else {
      pieces = (done + rows.filter { !$0.isDone }).map { Piece(colorHex: $0.colorHex, isDone: $0.isDone) }
    }
  }
}

/// 위젯 머리의 날짜 글("12.1 화"). 요일은 기기 언어와 무관하게 한글이다.
enum TodayDateText {
  private static let weekdays = ["월", "화", "수", "목", "금", "토", "일"]

  static func short(_ day: CalendarDate) -> String {
    "\(day.month).\(day.day) \(weekdays[day.isoWeekday - 1])"
  }

  static func short(_ date: Date, timeZone: TimeZone = .current) -> String {
    short(CalendarDate.today(in: timeZone, now: date))
  }

  /// 대형 달력 머리의 "2026년 12월".
  static func monthTitle(_ day: CalendarDate) -> String {
    "\(day.year)년 \(day.month)월"
  }

  /// 목록 머리의 날짜 글. 오늘이면 "오늘 · 12.2 수", 다른 날이면 "12.5 토".
  static func listHeader(for day: CalendarDate, today: CalendarDate) -> String {
    day == today ? "오늘 · \(short(day))" : short(day)
  }

  /// 달력 칸을 한 요소로 읽을 때의 날짜 말("12월 5일").
  static func spoken(_ day: CalendarDate) -> String {
    "\(day.month)월 \(day.day)일"
  }
}

/// 위젯이 앱을 여는 주소. 앱의 `AppDeepLink`가 받는 `thinktodo://add`, `thinktodo://day/<날짜>`와 같아야 한다(테스트가 맞는지 본다).
enum TodayLink {
  static let add = URL(string: "thinktodo://add")!

  /// 그 날의 목록을 여는 주소(`thinktodo://day/2026-12-04`).
  static func day(_ date: CalendarDate) -> URL {
    URL(string: "thinktodo://day/\(date.string)")!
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
