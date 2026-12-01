import Foundation
import ThinkTodoCore

/// 창 전체에서 고른 할 일 하나. 같은 UUID라도 어느 모델이 그 할 일을 들고 있는지 알아야 상세가 그 모델로 저장한다.
struct MacSelection: Hashable, Sendable {
  enum Origin: Hashable, Sendable {
    /// 그 날짜의 칸(전날, 고른 날, 다음 날).
    case day(CalendarDate)
    /// 오늘의 밀린 일.
    case overdue
  }

  let id: UUID
  let origin: Origin
}
