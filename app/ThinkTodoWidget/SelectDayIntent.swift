import AppIntents
import Foundation
import ThinkTodoCore
import WidgetKit
import os

/// 위젯 대형 달력의 날짜 칸. 누른 날을 앱 그룹 `UserDefaults`에 적고(`SelectedDay`) 위젯을 다시 그려 아래 목록을 그 날 것으로 바꾼다.
/// 적은 지 1시간이 지나거나 자정이 지나면 오늘로 돌아온다(그 규칙은 `SelectedDay`와 `TodayTimeline`이 가진다).
///
/// 이 파일은 위젯 타깃에만 둔다(`ToggleTodoIntent`와 같은 이유로, 앱 프로세스에서 실행되지 않게 한다).
struct SelectDayIntent: AppIntent {
  static let title: LocalizedStringResource = "날짜 고르기"
  /// 단축어 앱에 내놓지 않는다. 위젯 달력이 쓰는 내부 동작이다.
  static let isDiscoverable = false

  private static let logger = Logger(subsystem: "ThinkTodoWidget", category: "SelectDayIntent")

  /// 고른 날(`yyyy-MM-dd`). `CalendarDate`는 인텐트 매개변수로 쓸 수 없어 글자로 받는다.
  @Parameter(title: "날짜") var day: String

  init() {}

  init(day: CalendarDate) {
    self.day = day.string
  }

  func perform() async throws -> some IntentResult {
    // 어떻게 끝나든(잘못된 날짜 포함) 위젯을 다시 그려 지금 상태를 보인다.
    // 다시 그리기 직전에 조작 시각을 남긴다: 그 타임라인이 동기화를 기다리느라 늦게 바뀌지 않게 한다(맥은 읽지 않는다).
    defer {
      SyncGate.recordInteraction(at: Date(), in: SharedStoreLocation.userDefaults)
      WidgetCenter.shared.reloadTimelines(ofKind: TodayWidget.kind)
    }
    guard let selected = CalendarDate(day) else {
      Self.logger.error("날짜 형식이 아니다: \(day, privacy: .public)")
      return .result()
    }
    SelectedDay.write(selected, at: Date(), to: SharedStoreLocation.userDefaults)
    return .result()
  }
}
