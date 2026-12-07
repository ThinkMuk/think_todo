import SwiftUI
import ThinkTodoCore
import ThinkTodoPersistence
import WidgetKit
import os

/// 오늘 할 일 위젯. 홈 화면(소형: 링, 중형: 링과 세 줄 체크, 대형: 월 달력과 고른 날 목록)과
/// 잠금화면(원형: 링, 직사각형: 두 줄과 메모 바로가기)을 한 `kind`로 낸다. 위젯을 편집해 스타일(기본·반투명)을 고른다.
/// 앱의 `reloadAllTimelines()`와 체크·날짜 고르기 인텐트의 `reloadTimelines(ofKind:)`가 이 `kind`만 알면 모든 크기가 함께 새로 그려진다.
struct TodayWidget: Widget {
  /// `Widget`은 메인 액터에 묶여 있어, 인텐트(`ToggleTodoIntent`, `SelectDayIntent`)가 이 값을 읽을 수 있게 `nonisolated`로 둔다.
  nonisolated static let kind = "TodayWidget"

  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: Self.kind, intent: TodayConfigurationIntent.self, provider: TodayProvider()) { entry in
      TodayWidgetView(entry: entry)
    }
    .configurationDisplayName("오늘 할 일")
    .description("오늘 남은 할 일을 링으로 보고, 중형과 대형에서는 할 일을 바로 체크합니다. 대형은 달력에서 날짜를 눌러 그 날의 목록을 봅니다. 잠금화면에서는 메모로 바로 갑니다.")
    // 잠금화면 크기(accessory)는 iOS에만 있다. 맥 WidgetKit에는 그 family가 없다.
    #if os(iOS)
      .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    #else
      .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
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
  /// 위젯 갤러리와 자리 표시용 예시. 실제 할 일이 아니다. 대형 달력에도 링이 보이게 날짜별 진행을 조금 채워 둔다.
  static func sample(at date: Date, style: WidgetStyleKind = .standard) -> TodayEntry {
    let today = CalendarDate.today(now: date)
    let content = Content.todos([
      Row(id: UUID(), title: "할 일 예시", isDone: false, colorHex: "#56CCF2"),
      Row(id: UUID(), title: "할 일 예시", isDone: false, colorHex: nil),
      Row(id: UUID(), title: "끝낸 할 일 예시", isDone: true, colorHex: "#6FCF97"),
    ])
    // 1~28일은 어느 달에도 있다. 3의 배수 날은 비워 둔다.
    var progress: [CalendarDate: DayProgress] = [:]
    for day in 1...28 where day % 3 != 0 {
      let total = 2 + day % 4
      let done = day % (total + 1)
      let segments = done > 0 ? [DayProgress.Segment(colorHex: "#6FCF97", done: done)] : []
      progress[CalendarDate(year: today.year, month: today.month, day: day)] = DayProgress(total: total, segments: segments)
    }
    return TodayEntry(date: date, content: content, today: today, style: style, monthProgress: progress)
  }

  /// 오늘 할 일을 저장소에서 읽는다(스냅샷). 저장소를 열 수 없으면 그 상태를 담은 항목을 돌려준다(던지지 않는다).
  static func load(now: Date, style: WidgetStyleKind) async -> TodayEntry {
    await loadEntries(now: now, style: style)[0]
  }

  /// 타임라인 항목들(지금, 고른 날 만료, 다음 자정)을 저장소를 한 번 열어 읽는다. 열 수 없으면 모든 항목이 그 상태를 담는다(던지지 않는다).
  /// 읽는 것: 항목들이 보여 줄 날들의 할 일(`daysToLoad`)과 그 달들의 날짜별 진행(`monthsToLoad`).
  static func loadEntries(now: Date, style: WidgetStyleKind) async -> [TodayEntry] {
    await loadEntries(now: now, style: style) { try WidgetStore.service() }
  }

  /// 읽을 서비스를 받는 쪽. 타임라인이 동기화에 쓴 저장소와 같은 인스턴스로 읽게 하려고 연 서비스를 넘긴다(`openService`가 던지면 열지 못한 것이다).
  static func loadEntries(
    now: Date, style: WidgetStyleKind, service openService: () throws -> TodoService
  ) async -> [TodayEntry] {
    let slots = TodayTimeline.slots(now: now, stored: SelectedDay.read(from: SharedStoreLocation.userDefaults))
    do {
      let service = try openService()
      var contents: [CalendarDate: Content] = [:]
      for day in TodayTimeline.daysToLoad(slots) {
        contents[day] = .todos(Row.rows(from: try await service.day(day)))
      }
      var progress: [CalendarDate: DayProgress] = [:]
      for month in TodayTimeline.monthsToLoad(slots) {
        progress.merge(try await service.monthProgress(year: month.year, month: month.month)) { _, new in new }
      }
      return TodayTimeline.entries(slots: slots, style: style, contents: contents, progress: progress)
    } catch {
      // 컨테이너가 없는 경우는 `WidgetStore`가 이미 남겼다. 파일을 못 여는 경우까지 원인을 가릴 수 있게 여기서도 남긴다.
      WidgetStore.logger.error("오늘 할 일을 읽지 못했다: \(String(describing: error), privacy: .public)")
      return TodayTimeline.entries(slots: slots, style: style, contents: [:], progress: [:])
    }
  }
}

/// 항목은 셋까지다: 지금, 고른 날이 살아 있다면 그 만료 시각(오늘 목록으로 돌아옴), 다음 자정(날이 바뀜).
/// WidgetKit이 갱신을 늦춰도 그 시각에 맞게 화면이 바뀐다.
///
/// 맥은 그다음 자정에 새로 읽는다. 그 사이의 변경은 앱의 `reloadAllTimelines()`와 체크·날짜 고르기 인텐트의 `reloadTimelines(ofKind:)`가 알린다.
/// 아이폰은 타임라인을 만들 때 직접 서버와 맞춘다(`WidgetSync`, 마지막 시도 15분 뒤부터). 그래서 지금부터 15분 뒤에 새로 받게 하고
/// (WidgetKit이 늦출 수 있다), 맞춘 뒤 같은 저장소로 읽는다. 맞추지 못해도(오프라인, 키 없음, 마감) 로컬 데이터를 그린다.
/// 체크·날짜 고르기 직후의 타임라인은 맞추지 않고 곧바로 읽으며, 미뤄진 동기화가 곧 돌도록 90초 뒤에 새로 받게 한다(`SyncGate.refreshInterval`).
/// `snapshot`(갤러리, 미리보기)은 맞추지 않는다.
struct TodayProvider: AppIntentTimelineProvider {
  func placeholder(in context: Context) -> TodayEntry {
    .sample(at: .now)
  }

  func snapshot(for configuration: TodayConfigurationIntent, in context: Context) async -> TodayEntry {
    let style = configuration.style.kind
    if context.isPreview { return .sample(at: .now, style: style) }
    return await TodayEntry.load(now: .now, style: style)
  }

  func timeline(for configuration: TodayConfigurationIntent, in context: Context) async -> Timeline<TodayEntry> {
    let now = Date()
    let style = configuration.style.kind
    #if os(iOS)
      // 저장소를 한 번만 연다: 맞춘 저장소 그대로 읽어서 방금 받은 변경이 이 타임라인에 들어간다. 열지 못하면 동기화 없이 열 수 없는 상태를 그린다.
      let opened = Result { try WidgetStore.open() }
      var synced: SyncGate.Result?
      if case .success(let open) = opened { synced = await WidgetSync.syncIfDue(store: open.store, now: now) }
      let entries = await TodayEntry.loadEntries(now: now, style: style) { try opened.get().service }
      return Timeline(
        entries: entries,
        policy: .after(TodayTimeline.refreshDate(after: now, interval: SyncGate.refreshInterval(after: synced))))
    #else
      let entries = await TodayEntry.loadEntries(now: now, style: style)
      return Timeline(entries: entries, policy: .after(TodayTimeline.reloadDate(after: now)))
    #endif
  }
}
