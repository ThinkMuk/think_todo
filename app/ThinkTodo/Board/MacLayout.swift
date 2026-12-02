import CoreGraphics

/// 창의 내용 폭에서 맥 보드의 단계와 보이는 칸, 칸 폭을 정한다. 기준은 전체 화면인지가 아니라 폭이다.
struct MacLayout: Equatable {
  enum Tier {
    case compact
    case wide
  }

  /// 사이드바 오른쪽의 칸. `detail`은 고른 할 일이 있을 때 오늘 칸 바로 오른쪽 자리를 대신한다.
  /// `aside`는 좁은 창에서 읽을거리와 채용을 한 칸으로 합친 곁 칸이다.
  enum Column: Hashable {
    case today
    case reading
    case jobs
    case aside
    case detail
  }

  let tier: Tier
  /// 왼쪽부터 보이는 칸(사이드바 제외).
  let columns: [Column]

  // 고정 폭과 창 크기(pt). 설계 2절.
  static let sidebarWidth: CGFloat = 300
  static let readingWidth: CGFloat = 320
  static let jobsWidth: CGFloat = 300
  static let asideWidth: CGFloat = 300
  static let wideDetailWidth: CGFloat = 320
  static let compactDetailWidth: CGFloat = 300
  /// 패널의 오른쪽·아래 여백.
  static let panelMargin: CGFloat = 12
  /// 칸 사이.
  static let columnGap: CGFloat = 12
  static let todayMinWidth: CGFloat = 360
  static let minWindowWidth: CGFloat = 1000
  static let minWindowHeight: CGFloat = 600

  private static let wideMinWidth: CGFloat = 1440

  /// 넓은 창은 오늘 · 읽을거리 · 채용, 좁은 창은 오늘 · 곁 칸. 할 일을 고르면 상세가 오늘 바로 오른쪽 칸(읽을거리, 곁 칸)을 대신한다.
  static func make(width: CGFloat, hasSelection: Bool) -> MacLayout {
    if width >= wideMinWidth {
      return MacLayout(tier: .wide, columns: [.today, hasSelection ? .detail : .reading, .jobs])
    }
    return MacLayout(tier: .compact, columns: [.today, hasSelection ? .detail : .aside])
  }

  /// 상세 칸의 폭. 대신하는 칸(넓은 창은 읽을거리, 좁은 창은 곁 칸)과 같다.
  var detailWidth: CGFloat { tier == .wide ? Self.wideDetailWidth : Self.compactDetailWidth }

  /// 폭이 정해진 칸의 폭. 오늘 칸은 정해지지 않고 남는 폭을 받는다(nil).
  func fixedWidth(of column: Column) -> CGFloat? {
    switch column {
    case .today: nil
    case .reading: Self.readingWidth
    case .jobs: Self.jobsWidth
    case .aside: Self.asideWidth
    case .detail: detailWidth
    }
  }

  /// 창 폭에서 사이드바, 오른쪽 여백, 칸 사이, 고정 폭 칸을 뺀 나머지가 오늘 칸의 폭이다. 최소 폭 밑으로는 줄지 않는다.
  func widths(windowWidth: CGFloat) -> [Column: CGFloat] {
    let gaps = CGFloat(max(columns.count - 1, 0)) * Self.columnGap
    let fixed = columns.compactMap(fixedWidth(of:)).reduce(0, +)
    let room = windowWidth - Self.sidebarWidth - Self.panelMargin - gaps - fixed
    var result: [Column: CGFloat] = [:]
    for column in columns {
      result[column] = fixedWidth(of: column) ?? max(Self.todayMinWidth, room)
    }
    return result
  }

  func width(of column: Column, windowWidth: CGFloat) -> CGFloat? {
    widths(windowWidth: windowWidth)[column]
  }
}
