import SwiftUI
import ThinkTodoCore
import ThinkTodoPersistence
import WidgetKit
import os

/// 오늘 할 일만 보이는 위젯. 소형과 중형은 같은 줄 수(`maxLines`)를 쓰고 중형은 제목이 더 길게 보인다.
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
/// 대체 경로는 앱의 Application Support인데 위젯은 그 폴더를 볼 수 없어서, 빈 저장소를 열어 "오늘 할 일 없음"으로 보이게 되기 때문이다.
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
        Row(id: UUID(), title: "할 일 예시", isDone: false),
        Row(id: UUID(), title: "할 일 예시", isDone: false),
        Row(id: UUID(), title: "끝낸 할 일 예시", isDone: true),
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
  /// 소형과 중형이 같은 높이라 같은 줄 수다. "외 n개" 줄도 한 줄로 센다.
  static let maxLines = 4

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
      message("저장소를 열 수 없습니다")
    case .todos(let rows) where rows.isEmpty:
      message("오늘 할 일 없음")
    case .todos(let rows):
      let layout = TodayLayout(rows: rows, capacity: Self.maxLines)
      VStack(alignment: .leading, spacing: 4) {
        ForEach(layout.visible) { row in
          TodayRowView(row: row)
        }
        if layout.hiddenCount > 0 {
          Text("외 \(layout.hiddenCount)개")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
    }
  }

  private func message(_ text: String) -> some View {
    Text(text)
      .font(.subheadline)
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
  }
}

private struct TodayRowView: View {
  let row: TodayEntry.Row

  var body: some View {
    HStack(spacing: 6) {
      Button(intent: ToggleTodoIntent(todoID: row.id, isDone: !row.isDone)) {
        Image(systemName: row.isDone ? "checkmark.circle.fill" : "circle")
          .font(.title3)
          .foregroundStyle(row.isDone ? DesignTokens.Palette.done : DesignTokens.Palette.textSecondary)
      }
      .buttonStyle(.plain)
      Text(row.title)
        .font(.subheadline)
        .lineLimit(1)
        .strikethrough(row.isDone)
        .foregroundStyle(row.isDone ? .secondary : .primary)
    }
  }
}
