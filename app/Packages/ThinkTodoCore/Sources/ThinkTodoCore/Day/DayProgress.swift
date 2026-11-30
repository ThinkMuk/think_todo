import Foundation

/// 달력 한 칸에 그릴 그날의 진행. 완료한 할 일을 카테고리 색별로 나눠 둔다.
public struct DayProgress: Equatable, Sendable {
  public struct Segment: Equatable, Sendable {
    /// `nil`은 미분류, 또는 삭제된(혹은 아직 모르는) 카테고리.
    public let colorHex: String?
    /// 그 카테고리에서 완료한 할 일 수. 항상 1 이상이다.
    public let done: Int

    public init(colorHex: String?, done: Int) {
      self.colorHex = colorHex
      self.done = done
    }
  }

  /// 그날 할 일 수. 삭제된 것과 루틴 후보는 세지 않는다. 항상 1 이상이다(할 일이 없는 날은 만들지 않는다).
  public let total: Int
  /// 완료가 있는 카테고리만. `TodoService.categories()`와 같은 순서이고, `nil`은 맨 뒤에 하나만 둔다.
  /// 색이 같은 카테고리라도 합치지 않는다.
  public let segments: [Segment]

  public init(total: Int, segments: [Segment]) {
    self.total = total
    self.segments = segments
  }

  /// 완료한 할 일 수.
  public var done: Int { segments.reduce(0) { $0 + $1.done } }
}
