/// 주간 띠 한 칸의 눈금. 할 일 하나가 눈금 하나이고, 끝낸 것이 앞에 선다.
struct WeekTicks: Equatable, Sendable {
  /// true = 끝냄.
  let marks: [Bool]
  /// 눈금이 칸에 다 안 들어가 일부만 그렸다. 마지막 자리에 "+"를 그린다.
  let overflow: Bool

  /// 전체가 `limit`을 넘으면 눈금은 `limit - 1`개만 그리고 넘침을 표시한다(마지막 자리가 "+"의 몫).
  /// 끝낸 비율은 앞에서부터 `done`개까지, 자른 개수 안에서만 보인다.
  static func make(total: Int, done: Int, limit: Int = 8) -> WeekTicks {
    guard total > 0 else { return WeekTicks(marks: [], overflow: false) }
    let limit = max(limit, 1)
    let overflow = total > limit
    let shown = overflow ? limit - 1 : total
    let doneCount = min(max(done, 0), total)
    return WeekTicks(marks: (0..<shown).map { $0 < doneCount }, overflow: overflow)
  }
}
