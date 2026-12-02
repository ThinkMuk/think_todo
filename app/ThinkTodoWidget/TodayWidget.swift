import SwiftUI
import ThinkTodoCore
import ThinkTodoPersistence
import WidgetKit
import os

/// 오늘 할 일 위젯. 홈 화면(소형: 링, 중형: 두 줄 체크와 메모 줄)과 잠금화면(원형: 링, 직사각형: 두 줄과 메모 바로가기)을 한 `kind`로 낸다.
/// 앱의 `reloadAllTimelines()`와 체크 인텐트의 `reloadTimelines(ofKind:)`가 이 `kind`만 알면 모든 크기가 함께 새로 그려진다.
struct TodayWidget: Widget {
  /// `Widget`은 메인 액터에 묶여 있어, 인텐트(`ToggleTodoIntent`)가 이 값을 읽을 수 있게 `nonisolated`로 둔다.
  nonisolated static let kind = "TodayWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: Self.kind, provider: TodayProvider()) { entry in
      TodayWidgetView(entry: entry)
    }
    .configurationDisplayName("오늘 할 일")
    .description("오늘 남은 할 일을 링으로 보고, 중형에서는 두 줄을 바로 체크하고 메모를 남깁니다. 잠금화면에서는 메모로 바로 갑니다.")
    // 잠금화면 크기(accessory)는 iOS에만 있다. 맥 WidgetKit에는 그 family가 없다.
    #if os(iOS)
      .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    #else
      .supportedFamilies([.systemSmall, .systemMedium])
    #endif
    // 기본 여백을 끈다. 홈 화면 크기는 안쪽 여백 16을 화면(`TodayWidgetView`)이 직접 주고, 잠금화면 크기도 거기서 가장자리를 정한다.
    .contentMarginsDisabled()
  }
}

// MARK: - 저장소

/// 위젯 프로세스(타임라인 공급자와 인텐트)가 저장소를 여는 곳. 열 때마다 새로 연다(캐시하지 않는다).
///
/// 앱 그룹 컨테이너를 못 얻으면 `SharedStoreLocation.url`처럼 대체 경로로 빠지지 않고 던진다.
/// 대체 경로는 앱의 Application Support인데 위젯은 그 폴더를 볼 수 없어서, 빈 저장소를 열어 "오늘 할 일이 없어요"로 보이게 되기 때문이다.
///
/// 맥은 그룹에 저장소 파일이 없을 때도 던진다(같은 오류). 위젯이 빈 저장소를 먼저 만들면 앱이 옛 위치에서 옮겨 오는 이전
/// (`LegacyStoreMigration`)이 "그룹에 저장소가 있다"며 건너뛰기 때문이다. 저장소는 앱이 만든다.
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
      logger.error("앱 그룹 컨테이너를 얻을 수 없다: \(SharedStoreLocation.appGroupID ?? "(그룹 ID 없음)", privacy: .public)")
      throw OpenError.noAppGroupContainer
    }
    let storeURL = container.appending(path: SharedStoreLocation.fileName)
    #if os(macOS)
      guard FileManager.default.fileExists(atPath: storeURL.path) else {
        logger.error("그룹에 저장소 파일이 아직 없다(앱을 먼저 열어야 한다): \(storeURL.lastPathComponent, privacy: .public)")
        throw OpenError.noAppGroupContainer
      }
    #endif
    let store = try SwiftDataStore(url: storeURL)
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

