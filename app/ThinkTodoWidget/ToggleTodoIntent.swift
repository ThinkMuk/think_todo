import AppIntents
import Foundation
import ThinkTodoCore
import WidgetKit
import os

/// 위젯의 체크 버튼. 위젯 확장 프로세스에서 공유 저장소에 `TodoService.toggleDone`을 부른다.
/// 바뀐 할 일은 코어가 미전송으로 표시하므로, 앱이 다음에 앞으로 올 때 서버로 올라간다(위젯에는 동기화가 없다).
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

  init() {}

  init(todoID: UUID) {
    self.todoID = todoID.uuidString
  }

  func perform() async throws -> some IntentResult {
    do {
      guard let id = UUID(uuidString: todoID) else { return .result() }
      try await WidgetStore.service().toggleDone(id)
    } catch {
      // 다른 기기에서 지워졌거나 저장소를 못 여는 경우다. 던지지 않고 아래에서 위젯을 다시 그려 지금 상태를 보인다.
      Self.logger.error("체크 전환 실패: \(todoID, privacy: .public) \(String(describing: error), privacy: .public)")
    }
    WidgetCenter.shared.reloadTimelines(ofKind: TodayWidget.kind)
    return .result()
  }
}
