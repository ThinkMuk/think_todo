import AppIntents
import Foundation
import ThinkTodoCore
import WidgetKit
import os

/// 위젯의 체크 버튼. 위젯 확장 프로세스에서 공유 저장소의 할 일을 `isDone`(버튼을 그린 시점 기준의 목표 상태)으로 만든다.
/// "뒤집기"가 아니다: 버튼을 두 번 눌렀거나 화면이 낡아 이미 목표 상태면 아무것도 쓰지 않는다(`TodoToggle.shouldToggle`).
/// 바뀐 할 일은 코어가 미전송으로 표시한다. 아이폰은 다시 만드는 타임라인이 마지막 시도 15분을 넘겼을 때 직접 서버로 올린다(`WidgetSync`).
/// 단 그 타임라인이 곧바로(5초 안) 오면 눌린 결과를 먼저 보이려고 건너뛰고, 90초 뒤 다시 만드는 타임라인이 올린다(`SyncGate`의 조작 시각).
/// 15분 안이거나 맥이면 앱이 다음에 앞으로 올 때 올라간다(맥 위젯에는 동기화가 없다).
///
/// 이 파일은 위젯 타깃에만 둔다. 앱 타깃에도 있으면 시스템이 앱 프로세스에서 실행할 수 있고,
/// 그러면 앱 안에 `SwiftDataStore` 인스턴스가 둘이 된다.
struct ToggleTodoIntent: AppIntent {
  static let title: LocalizedStringResource = "할 일 완료 전환"
  /// 단축어 앱에 내놓지 않는다. 위젯 버튼이 쓰는 내부 동작이다.
  static let isDiscoverable = false

  private static let logger = Logger(subsystem: "ThinkTodoWidget", category: "ToggleTodoIntent")

  /// 할 일 id(`UUID` 문자열). `UUID`는 인텐트 매개변수로 쓸 수 없어 글자로 받는다.
  @Parameter(title: "할 일") var todoID: String
  /// 누른 뒤에 되어야 하는 상태(위젯 줄에서는 `!row.isDone`).
  @Parameter(title: "완료 여부") var isDone: Bool

  init() {}

  init(todoID: UUID, isDone: Bool) {
    self.todoID = todoID.uuidString
    self.isDone = isDone
  }

  func perform() async throws -> some IntentResult {
    // 어떻게 끝나든(오류, 이미 목표 상태, 잘못된 id) 위젯을 다시 그려 지금 상태를 보인다.
    // 다시 그리기 직전에 조작 시각을 남긴다: 그 타임라인이 동기화를 기다리느라 늦게 바뀌지 않게 한다(맥은 읽지 않는다).
    defer {
      SyncGate.recordInteraction(at: Date(), in: SharedStoreLocation.userDefaults)
      WidgetCenter.shared.reloadTimelines(ofKind: TodayWidget.kind)
    }
    do {
      guard let id = UUID(uuidString: todoID) else { return .result() }
      let (store, service) = try WidgetStore.open()
      if TodoToggle.shouldToggle(id, to: isDone, in: try await store.fetchAll().todos) {
        try await service.toggleDone(id)
      }
    } catch {
      // 저장소를 못 여는 경우, 또는 읽은 뒤 다른 기기에서 지워진 경우다. 던지지 않는다.
      Self.logger.error("체크 전환 실패: \(todoID, privacy: .public) \(String(describing: error), privacy: .public)")
    }
    return .result()
  }
}
