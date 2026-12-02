import Foundation

/// 홈 화면 위젯의 치수(pt). 설계 문서 3절의 값을 한곳에 모았다.
///
/// 이 파일은 Foundation만 쓰는 순수 계산이라 앱 테스트 타깃도 같은 파일을 함께 컴파일해 테스트한다(`WidgetLayoutTests`).
/// 뷰는 여기 있는 값만 쓴다. 대형 목록의 줄 수는 이 값에서 계산한다(`WidgetLayout.largeListLines`).
enum WidgetMetrics {
  /// 위젯 가장자리와 내용 사이(`.contentMarginsDisabled()`라 우리가 직접 둔다). 세 크기 모두 같다.
  static let margin: CGFloat = 16

  /// 대형(설계 문서의 기준 크기 338×354, 안쪽 306×322).
  enum Large {
    static let headerHeight: CGFloat = 22
    static let headerGap: CGFloat = 6
    static let weekdayRowHeight: CGFloat = 11
    static let weekdayGap: CGFloat = 4

    // 날짜 칸: 위 0.5 + 링 + 사이 + 숫자 줄 + 아래 0.5. 링 안의 `완료/전체`가 아니라 링 아래 줄이 숫자다.
    static let cellVerticalInset: CGFloat = 0.5
    static let ringSize: CGFloat = 20
    static let ringLineWidth: CGFloat = 2.2
    static let ringNumberGap: CGFloat = 2
    static let numberRowHeight: CGFloat = 9
    static let weekRowHeight: CGFloat = cellVerticalInset + ringSize + ringNumberGap + numberRowHeight + cellVerticalInset

    // 달력과 할 일 목록 사이 구분선: 위 6 + 선 1 + 아래 6.
    static let dividerGap: CGFloat = 6
    static let dividerThickness: CGFloat = 1
    static let dividerBlockHeight: CGFloat = dividerGap + dividerThickness + dividerGap

    static let todoHeaderHeight: CGFloat = 14
    static let todoHeaderGap: CGFloat = 6

    // 목록 면의 안쪽 여백: 위 3 + 아래 3, 좌우 10.
    static let listTopInset: CGFloat = 3
    static let listBottomInset: CGFloat = 3
    static let listVerticalInset: CGFloat = listTopInset + listBottomInset
    static let listHorizontalInset: CGFloat = 10

    static let todoRowHeight: CGFloat = 24
    /// "+n개 더" 줄. 할 일 줄과 같은 높이라 마지막 줄 자리를 그대로 바꿔 끼운다.
    static let moreRowHeight: CGFloat = 24

    /// 달력의 주 수(4, 5, 6)와 상관없이 목록 줄이 아닌 곳이 차지하는 높이: 머리, 요일 줄, 구분선, 할 일 머리, 목록 면 여백.
    static let fixedHeight: CGFloat =
      headerHeight + headerGap + weekdayRowHeight + weekdayGap + dividerBlockHeight
      + todoHeaderHeight + todoHeaderGap + listVerticalInset
  }

  /// 중형(왼쪽 링 열, 오른쪽 머리와 줄 셋). 안쪽 높이는 158 - 2 × 16 = 126.
  enum Medium {
    static let ringColumnWidth: CGFloat = 76
    static let ringSize: CGFloat = 64
    static let ringLineWidth: CGFloat = 6
    static let ringTextGap: CGFloat = 10
    static let columnGap: CGFloat = 16

    static let headerHeight: CGFloat = 22
    static let headerGap: CGFloat = 8
    /// 목록 면의 위·아래 여백(3 + 3).
    static let listVerticalInset: CGFloat = 6
    /// 보이는 할 일 줄 수. 넘치면 이 아래에 "+n개 더" 줄이 더 붙는다.
    static let rows = 3
    static let rowHeight: CGFloat = 24
    static let moreRowHeight: CGFloat = 18
  }

  /// 소형(머리, 링, 한 줄 캡션).
  enum Small {
    static let headerHeight: CGFloat = 16
    static let headerGap: CGFloat = 8
    static let ringSize: CGFloat = 80
    static let ringLineWidth: CGFloat = 7
  }
}

enum WidgetLayout {
  /// 아래로 내려 읽는 노이즈 허용치(pt). 화면이 알려 주는 높이가 321.999…처럼 나와도 한 줄을 잃지 않게 한다.
  private static let heightTolerance: CGFloat = 0.01

  /// 대형 목록에 들어가는 줄 수. 달력이 먼저 자리를 차지하고(주 수 × 주 줄 높이) 남은 높이를 줄 높이로 나눈 몫이다.
  /// 안쪽 높이 322에서 6주 2줄, 5주 3줄, 4주 4줄이다. 모자라면 0이다.
  /// - Parameters:
  ///   - availableHeight: 위젯 안쪽(여백을 뺀) 높이. 위젯이 실제로 받은 높이를 쓴다.
  ///   - weekCount: 이번 달 달력의 주 수(4, 5, 6).
  static func largeListLines(availableHeight: CGFloat, weekCount: Int) -> Int {
    let large = WidgetMetrics.Large.self
    let free = availableHeight - large.fixedHeight - CGFloat(max(weekCount, 0)) * large.weekRowHeight
    guard free > 0 else { return 0 }
    return max(0, Int(((free + heightTolerance) / large.todoRowHeight).rounded(.down)))
  }
}

/// 목록에 그릴 할 일 줄과 "+n개 더" 줄. 넘치면 마지막 줄 자리를 "+n개 더"로 바꾸거나(대형) 줄을 하나 더한다(중형).
struct TodoListSlots: Equatable, Sendable {
  enum More: Equatable, Sendable {
    /// 마지막 줄 자리가 "+n개 더"가 된다(`visible = lines - 1`). 대형은 줄 수가 높이로 정해져 있어 줄을 더할 수 없다.
    case replacesLastLine
    /// 줄은 다 그리고 그 아래에 "+n개 더" 줄이 더 붙는다(`visible = lines`). 중형이다.
    case extraLine
  }

  /// 그릴 할 일 줄 수.
  let visibleCount: Int
  /// "+n개 더"의 n. 보이지 않는 줄 가운데 안 끝낸 것만 센다(설계 3.1: 옛 `TodayLayout.hiddenRemainingCount`와 같다). 0이면 그 줄을 그리지 않는다.
  let moreCount: Int

  /// - Parameters:
  ///   - isDone: 그 날의 할 일을 목록 순서대로 늘어놓은 끝냄 여부.
  ///   - lines: 할 일 줄이 들어갈 수 있는 줄 수. 0 이하면 아무것도 그리지 않는다("+n개 더"를 둘 자리도 없다).
  ///
  /// 넘쳐도 숨는 줄이 모두 끝낸 것이면 "+n개 더"는 0이고 그 줄을 그리지 않는다(옛 함수가 그랬다). 대형(`.replacesLastLine`)은
  /// 그때 마지막 줄 자리를 비우지 않고 줄 수만큼 다 보인다.
  init(isDone: [Bool], lines: Int, more: More) {
    guard lines > 0 else {
      visibleCount = 0
      moreCount = 0
      return
    }
    if isDone.count <= lines {
      visibleCount = isDone.count
      moreCount = 0
      return
    }
    /// `shown`줄을 보였을 때 그 뒤에 숨는 줄 가운데 안 끝낸 것의 수.
    func unfinished(after shown: Int) -> Int {
      isDone.dropFirst(shown).filter { !$0 }.count
    }
    switch more {
    case .extraLine:
      visibleCount = lines
      moreCount = unfinished(after: lines)
    case .replacesLastLine:
      if unfinished(after: lines) == 0 {
        visibleCount = lines
        moreCount = 0
      } else {
        visibleCount = lines - 1
        moreCount = unfinished(after: lines - 1)
      }
    }
  }

  static func moreText(_ count: Int) -> String {
    "+\(count)개 더"
  }
}
