import CoreGraphics

/// 창의 내용 폭에서 맥 보드의 단계와 보이는 칸을 정한다. 기준은 전체 화면인지가 아니라 폭이다.
struct MacLayout: Equatable {
  enum Tier {
    case narrow
    case regular
    case wide
  }

  /// 패널 안의 칸. `detail`은 고른 할 일이 있을 때 맨 오른쪽 자리를 차지한다.
  enum Column: Hashable {
    case previous
    case picked
    case next
    case detail
    case aside
  }

  let tier: Tier
  /// 왼쪽부터 보이는 칸(사이드바 제외).
  let columns: [Column]

  // 고정 폭과 창 크기(pt).
  static let sidebarWidth: CGFloat = 280
  static let asideWidth: CGFloat = 300
  static let detailWidth: CGFloat = 280
  static let sideDayMinWidth: CGFloat = 200
  static let pickedMinWidth: CGFloat = 360
  static let minWindowWidth: CGFloat = 1000
  static let minWindowHeight: CGFloat = 600

  // 경계는 사이드바 + 패널 여백 + 칸 합에 여유를 둔 값이다(설계 3절).
  private static let regularMinWidth: CGFloat = 1160
  private static let wideMinWidth: CGFloat = 1440

  /// 맨 오른쪽 자리는 고른 할 일이 있으면 상세가, 없으면 다음 날 칸(넓은 창은 곁 칸)이 맡는다.
  static func make(width: CGFloat, hasSelection: Bool) -> MacLayout {
    if width >= wideMinWidth {
      return MacLayout(tier: .wide, columns: [.previous, .picked, .next, hasSelection ? .detail : .aside])
    }
    if width >= regularMinWidth {
      return MacLayout(tier: .regular, columns: [.previous, .picked, hasSelection ? .detail : .next])
    }
    return MacLayout(tier: .narrow, columns: [.picked, hasSelection ? .detail : .next])
  }

  /// 밀린 일 묶음을 고른 날 칸 안에 둔다. 넓은 창은 곁 칸이 맡는다.
  var showsOverdueInPicked: Bool { tier != .wide }
  /// 루틴 후보 묶음을 고른 날 칸 안에 둔다. 넓은 창은 곁 칸이 맡는다.
  var showsCandidatesInPicked: Bool { tier != .wide }
}
