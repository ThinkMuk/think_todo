import SwiftUI
import ThinkTodoCore
import ThinkTodoPersistence
import WidgetKit
import os

/// 오늘 할 일만 보이는 위젯. 머리글 아래로 중형은 4줄, 소형은 4줄이 들어가면 4줄 아니면 3줄이고 중형은 제목이 더 길게 보인다.
struct TodayWidget: Widget {
  /// `Widget`은 메인 액터에 묶여 있어, 인텐트(`ToggleTodoIntent`)가 이 값을 읽을 수 있게 `nonisolated`로 둔다.
  nonisolated static let kind = "TodayWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: Self.kind, provider: TodayProvider()) { entry in
      TodayWidgetView(entry: entry)
    }
    .configurationDisplayName("오늘 할 일")
    .description("오늘 할 일을 보고 체크합니다.")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

// MARK: - 저장소

/// 위젯 프로세스(타임라인 공급자와 인텐트)가 저장소를 여는 곳. 열 때마다 새로 연다(캐시하지 않는다).
///
/// 앱 그룹 컨테이너를 못 얻으면 `SharedStoreLocation.url`처럼 대체 경로로 빠지지 않고 던진다.
/// 대체 경로는 앱의 Application Support인데 위젯은 그 폴더를 볼 수 없어서, 빈 저장소를 열어 "오늘 할 일이 없어요"로 보이게 되기 때문이다.
enum WidgetStore {
  enum OpenError: Error {
    case noAppGroupContainer
  }

  fileprivate static let logger = Logger(subsystem: "ThinkTodoWidget", category: "WidgetStore")

  static func service() throws -> TodoService {
    try open().service
  }

  /// 저장소와 그 위의 서비스. 인텐트가 서비스를 부르기 전에 현재 상태를 읽을 때 같은 저장소를 쓰려고 둘 다 돌려준다.
  static func open() throws -> (store: SwiftDataStore, service: TodoService) {
    guard let container = SharedStoreLocation.groupContainerURL else {
      logger.error("앱 그룹 컨테이너를 얻을 수 없다: \(SharedStoreLocation.appGroupID, privacy: .public)")
      throw OpenError.noAppGroupContainer
    }
    let store = try SwiftDataStore(url: container.appending(path: SharedStoreLocation.fileName))
    return (store, TodoService(store: store))
  }
}

// MARK: - 타임라인

extension TodayEntry: TimelineEntry {
  /// 위젯 갤러리와 자리 표시용 예시. 실제 할 일이 아니다.
  static func sample(at date: Date) -> TodayEntry {
    TodayEntry(
      date: date,
      content: .todos([
        Row(id: UUID(), title: "할 일 예시", isDone: false, colorHex: "#56CCF2"),
        Row(id: UUID(), title: "할 일 예시", isDone: false, colorHex: nil),
        Row(id: UUID(), title: "끝낸 할 일 예시", isDone: true, colorHex: "#6FCF97"),
      ]))
  }

  /// 오늘 할 일을 저장소에서 읽는다. 저장소를 열 수 없으면 그 상태를 담은 항목을 돌려준다(던지지 않는다).
  static func load(now: Date) async -> TodayEntry {
    do {
      let snapshot = try await WidgetStore.service().day(CalendarDate.today(now: now))
      return TodayEntry(date: now, content: .todos(Row.rows(from: snapshot)))
    } catch {
      // 컨테이너가 없는 경우는 `WidgetStore`가 이미 남겼다. 파일을 못 여는 경우까지 원인을 가릴 수 있게 여기서도 남긴다.
      WidgetStore.logger.error("오늘 할 일을 읽지 못했다: \(String(describing: error), privacy: .public)")
      return TodayEntry(date: now, content: .storeUnavailable)
    }
  }

  /// 지금의 오늘 항목과 다음 자정의 내일 항목을 저장소를 한 번 열어 읽는다. 열 수 없으면 둘 다 그 상태를 담는다(던지지 않는다).
  static func loadEntries(now: Date) async -> [TodayEntry] {
    let days = TodayTimeline.days(now: now)
    do {
      let service = try WidgetStore.service()
      let today = try await service.day(days.today)
      let tomorrow = try await service.day(days.tomorrow)
      return TodayTimeline.entries(
        now: now, today: .todos(Row.rows(from: today)), tomorrow: .todos(Row.rows(from: tomorrow)))
    } catch {
      WidgetStore.logger.error("오늘 할 일을 읽지 못했다: \(String(describing: error), privacy: .public)")
      return TodayTimeline.entries(now: now, today: .storeUnavailable, tomorrow: .storeUnavailable)
    }
  }
}

/// 항목은 둘이다: 지금의 오늘, 그리고 다음 자정에 바뀌어 보일 내일(WidgetKit이 갱신을 늦춰도 날짜가 바뀐 시각에 맞다).
/// 그다음 자정에 새로 읽는다. 그 사이의 변경은 앱의 `reloadAllTimelines()`와 체크 인텐트의 `reloadTimelines(ofKind:)`가 알린다.
struct TodayProvider: TimelineProvider {
  func placeholder(in context: Context) -> TodayEntry {
    .sample(at: .now)
  }

  func getSnapshot(in context: Context, completion: @escaping @Sendable (TodayEntry) -> Void) {
    if context.isPreview {
      completion(.sample(at: .now))
      return
    }
    Task { completion(await TodayEntry.load(now: .now)) }
  }

  func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<TodayEntry>) -> Void) {
    Task {
      let now = Date()
      let entries = await TodayEntry.loadEntries(now: now)
      completion(Timeline(entries: entries, policy: .after(TodayTimeline.reloadDate(after: now))))
    }
  }
}

// MARK: - 화면

struct TodayWidgetView: View {
  /// 머리글 아래에 그릴 줄 수. "외 n개" 줄도 한 줄로 센다(머리글은 따로 센다).
  /// 중형은 늘 `fullLines`. 소형은 머리글과 함께 `fullLines`가 들어가면 그만큼, 아니면 `compactLines`를 `ViewThatFits`가 고른다.
  private static let fullLines = 4
  private static let compactLines = 3

  @Environment(\.widgetFamily) private var family

  let entry: TodayEntry

  var body: some View {
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .environment(\.colorScheme, DesignTokens.colorScheme)
      .containerBackground(DesignTokens.Palette.canvas, for: .widget)
  }

  @ViewBuilder private var content: some View {
    switch entry.content {
    case .storeUnavailable:
      message("저장소를 열지 못했어요")
    case .todos(let rows) where rows.isEmpty:
      message("오늘 할 일이 없어요")
    case .todos(let rows):
      if family == .systemSmall {
        // 줄 수마다 "외 n개"를 따로 셈하므로 그려진 줄 수와 숫자가 늘 맞는다.
        ViewThatFits(in: .vertical) {
          todoLines(rows, capacity: Self.fullLines)
          todoLines(rows, capacity: Self.compactLines)
        }
      } else {
        todoLines(rows, capacity: Self.fullLines)
      }
    }
  }

  /// 머리글, 할 일 줄, 모자라면 "외 n개". `capacity`는 머리글 아래 줄 수.
  private func todoLines(_ rows: [TodayEntry.Row], capacity: Int) -> some View {
    let layout = TodayLayout(rows: rows, capacity: capacity)
    return VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
      header(done: rows.filter(\.isDone).count, total: rows.count)
      ForEach(layout.visible) { row in
        TodayRowView(row: row)
      }
      if layout.hiddenCount > 0 {
        Text("외 \(layout.hiddenCount)개")
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
      }
    }
  }

  /// 앱의 오늘 화면 머리글을 줄인 모양: 왼쪽 "오늘", 오른쪽 둥근 숫자 `완료/전체`. 숫자는 목록 전체 기준이다(안 보이는 줄 포함).
  private func header(done: Int, total: Int) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Space.xs) {
      Text("오늘")
        .font(DesignTokens.Typography.heading)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
      Spacer(minLength: 0)
      Text("\(done)/\(total)")
        .font(DesignTokens.Typography.label)
        .fontDesign(.rounded)
        .monospacedDigit()
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .accessibilityLabel("\(total)개 중 \(done)개 완료")
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  private func message(_ text: String) -> some View {
    Text(text)
      .font(DesignTokens.Typography.label)
      .foregroundStyle(DesignTokens.Palette.textSecondary)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
  }
}

private struct TodayRowView: View {
  /// 체크 원의 지름과 줄 높이. 소형 위젯에 머리글과 네 줄이 함께 들어가야 해 앱(26)보다 작다.
  private static let checkSize: CGFloat = 20

  let row: TodayEntry.Row

  /// 위젯 바탕(canvas) 위에서 3:1이 되게 보정한 카테고리 색. 미분류는 `Palette.uncategorized`.
  private var markColor: Color {
    DesignTokens.categoryMarkColor(forHex: row.colorHex, on: DesignTokens.Palette.Hex.canvas)
  }

  var body: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      Button(intent: ToggleTodoIntent(todoID: row.id, isDone: !row.isDone)) {
        check
          .frame(width: Self.checkSize + DesignTokens.Space.xs, height: Self.checkSize, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      // 제목을 붙여 읽는다(아래 제목 글자는 숨긴다). 앱의 체크와 같은 말을 쓴다.
      .accessibilityLabel("\(row.title), \(row.isDone ? "완료 취소" : "완료로 표시")")
      Text(row.title)
        .font(DesignTokens.Typography.label)
        .lineLimit(1)
        .strikethrough(row.isDone)
        .foregroundStyle(row.isDone ? DesignTokens.Palette.textMuted : DesignTokens.Palette.textPrimary)
        .accessibilityHidden(true)
    }
  }

  /// 미완료: 카테고리 색 2pt 원. 완료: 같은 색으로 채운 원 + canvas 색 체크.
  private var check: some View {
    ZStack {
      if row.isDone {
        Circle().fill(markColor)
        Image(systemName: "checkmark")
          .resizable()
          .scaledToFit()
          .fontWeight(.bold)
          .foregroundStyle(DesignTokens.Palette.canvas)
          .frame(width: Self.checkSize * 0.46, height: Self.checkSize * 0.46)
      } else {
        Circle().strokeBorder(markColor, lineWidth: 2)
      }
    }
    .frame(width: Self.checkSize, height: Self.checkSize)
  }
}
