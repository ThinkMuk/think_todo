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

  // 칸 폭 규칙과 창 크기(pt). 설계 2절, 4절.
  static let sidebarWidth: CGFloat = 300
  /// 읽을거리 칸의 최소 폭(넓은 창). 읽을거리와 채용이 나눠 갖는 폭이 최소일 때의 폭이다.
  static let readingWidth: CGFloat = 320
  /// 채용 칸의 최소 폭(넓은 창).
  static let jobsWidth: CGFloat = 300
  /// 곁 칸의 최소 폭(좁은 창).
  static let asideMinWidth: CGFloat = 300
  /// 읽을거리와 채용을 합친 최소 폭(넓은 창). 읽을거리와 채용은 이 폭을 320 : 300으로 나눈다.
  static let sideMinWidth: CGFloat = readingWidth + jobsWidth
  /// 좁은 창에서 곁 칸이 칸들이 나눠 갖는 폭에서 차지하는 비율. 이 값 하나로 오늘 : 곁 칸 비율이 바뀐다.
  static let asideShare: CGFloat = 0.38
  /// 넓은 창에서 읽을거리와 채용이 칸들이 나눠 갖는 폭에서 차지하는 비율.
  static let sideShare: CGFloat = 0.40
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

  /// 칸 폭. 창 폭에서 사이드바, 오른쪽 여백, 칸 사이를 뺀 폭을 칸들이 나눠 갖는다(설계 4.1).
  /// 곁 칸(좁은 창)과 읽을거리+채용(넓은 창)은 비율로 자라되 최소 폭 밑으로 내려가지 않고, 오늘 칸이 나머지를 받는다(최소 360).
  /// 상세 칸의 폭은 대신하는 칸(넓은 창은 읽을거리, 좁은 창은 곁 칸)과 같다.
  func widths(windowWidth: CGFloat) -> [Column: CGFloat] {
    let gaps = CGFloat(max(columns.count - 1, 0)) * Self.columnGap
    let room = windowWidth - Self.sidebarWidth - Self.panelMargin - gaps
    let shared: [Column: CGFloat]
    let today: CGFloat
    switch tier {
    case .compact:
      let aside = max(Self.asideMinWidth, (Self.asideShare * room).rounded())
      today = max(Self.todayMinWidth, room - aside)
      shared = [.aside: aside, .detail: aside]
    case .wide:
      let side = max(Self.sideMinWidth, (Self.sideShare * room).rounded())
      let reading = (side * Self.readingWidth / Self.sideMinWidth).rounded()
      today = max(Self.todayMinWidth, room - side)
      shared = [.reading: reading, .detail: reading, .jobs: side - reading]
    }
    var result: [Column: CGFloat] = [:]
    for column in columns {
      result[column] = column == .today ? today : shared[column]
    }
    return result
  }

  func width(of column: Column, windowWidth: CGFloat) -> CGFloat? {
    widths(windowWidth: windowWidth)[column]
  }
}
