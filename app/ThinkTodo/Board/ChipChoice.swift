import Foundation

/// 입력 줄 카테고리 칩이 거르기를 따라가는 규칙(설계 6.4).
/// 거르기가 칩 값을 바꿨는지, 사용자가 직접 골랐는지를 구분해야 전체로 돌아올 때 직접 고른 값을 지우지 않는다.
struct ChipChoice: Equatable, Sendable {
  private(set) var selection: UUID?
  /// 지금 칩 값이 거르기가 바꾼 것인가. 사용자가 칩에서 고르면 꺼진다.
  private var movedByFilter = false

  /// 사용자가 칩에서 직접 골랐다.
  mutating func userPicked(_ id: UUID?) {
    selection = id
    movedByFilter = false
  }

  /// 사이드바의 거르기가 바뀌었다.
  /// 카테고리·미분류로 거르면 칩이 그쪽을 따라간다. 이미 같은 값이면 거르기가 바꾼 것이 아니므로 표시하지 않는다.
  /// 전체로 돌아올 때는 거르기가 바꾼 칩만 미분류로 되돌린다.
  mutating func filterChanged(to filter: CategoryFilter) {
    switch filter {
    case .category(let id): follow(id)
    case .uncategorized: follow(nil)
    case .all:
      guard movedByFilter else { return }
      selection = nil
      movedByFilter = false
    }
  }

  private mutating func follow(_ id: UUID?) {
    guard selection != id else { return }
    selection = id
    movedByFilter = true
  }
}
