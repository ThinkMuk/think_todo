/// 차오르는 원의 세 상태.
enum FillState: Equatable {
  /// 할 일이 없다.
  case empty
  /// 0 ≤ 끝낸 수 < 전체. 값은 끝낸 비율(0...1 미만).
  case progress(Double)
  /// 전부 끝냈다.
  case complete

  static func make(done: Int, total: Int) -> FillState {
    guard total > 0 else { return .empty }
    guard done < total else { return .complete }
    return .progress(Double(max(done, 0)) / Double(total))
  }
}
