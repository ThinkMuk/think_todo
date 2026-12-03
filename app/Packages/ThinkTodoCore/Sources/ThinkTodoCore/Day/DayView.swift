import Foundation

/// 하루 화면 하나를 그리는 데 필요한 읽기 결과. `TodoService.dayView`가 저장소를 좁게 읽어 한 번에 만든다.
/// 세 값은 `day(_:)`, `categories()`, `pastTodos(before:days:)`를 따로 부른 것과 같다.
public struct DayView: Sendable, Equatable {
  public let snapshot: DaySnapshot
  /// `TodoService.categories()`와 같다(삭제되지 않은 카테고리 전부).
  public let categories: [Category]
  /// 지난 날짜 조회 결과. `pastDays`가 nil이면 비어 있다.
  public let past: [PastTodo]
}
