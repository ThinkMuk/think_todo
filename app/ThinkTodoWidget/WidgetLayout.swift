import Foundation

/// 홈 화면 위젯의 치수(pt). 설계 문서 3절의 값을 한곳에 모았다. 크기, 모서리, 선 굵기, 글자 크기가 모두 여기에 있다.
///
/// 이 파일은 Foundation만 쓰는 순수 계산이라 앱 테스트 타깃도 같은 파일을 함께 컴파일해 테스트한다(`WidgetLayoutTests`).
/// 뷰는 여기 있는 값만 쓴다. 대형 목록의 줄 수는 이 값에서 계산한다(`WidgetLayout.largeListLines`).
/// 글꼴 굵기와 색은 이 파일에 없다(Foundation만 쓰므로). 글꼴 굵기는 뷰가, 색은 `WidgetTheme`가 정한다.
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

    // 고른 날 뒤의 둥근 사각.
    static let selectedCornerRadius: CGFloat = 8
    static let selectedHorizontalInset: CGFloat = 2

    // 시스템 모드에서 오늘 숫자 밑에 긋는 짧은 줄: 7 × 1, 링 틀 가운데에서 6.5 아래.
    static let todayMarkWidth: CGFloat = 7
    static let todayMarkThickness: CGFloat = 1
    static let todayMarkOffset: CGFloat = 6.5

    // 글자 크기.
    static let monthTitleFontSize: CGFloat = 15
    static let weekdayFontSize: CGFloat = 9.5
    static let dayNumberFontSize: CGFloat = 9.5
    static let dayRatioFontSize: CGFloat = 8
    static let listHeaderFontSize: CGFloat = 12
    static let listHeaderRatioFontSize: CGFloat = 11.5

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
    /// 링 아래 글 줄 높이. 빈 상태에서 글이 없어도 링 자리가 흔들리지 않게 이 높이를 항상 잡는다.
    static let ratioHeight: CGFloat = 14

    // 글자 크기.
    static let headerFontSize: CGFloat = 13
    static let ratioFontSize: CGFloat = 11.5
  }

  /// 소형(머리, 링, 한 줄 캡션).
  enum Small {
    static let headerHeight: CGFloat = 16
    static let headerGap: CGFloat = 8
    static let ringSize: CGFloat = 80
    static let ringLineWidth: CGFloat = 7
    /// 아래 글 한 줄 높이. 126 = 16 + 8 + 80 + 8 + 14.
    static let captionHeight: CGFloat = 14

    // 글자 크기.
    static let titleFontSize: CGFloat = 13
    static let dateFontSize: CGFloat = 12
    static let captionFontSize: CGFloat = 12
  }

  // 아래는 대형·중형·소형이 함께 쓰는 조각(`WidgetParts`)의 치수다.

  /// 링과 가운데 내용(`WidgetDial`). 선 굵기와 글자는 지름에 비례해, 지름 78일 때의 값을 `referenceDiameter`로 나눠 쓴다.
  enum Dial {
    static let referenceDiameter: CGFloat = 78
    /// 다 끝냈을 때 가운데 체크의 선 굵기(지름 78일 때).
    static let checkLineWidth: CGFloat = 2.4
    /// 비었을 때 가운데 더하기의 선 굵기(지름 78일 때).
    static let plusLineWidth: CGFloat = 2
    /// 남은 개수 글자 크기(지름 78일 때).
    static let numberFontSize: CGFloat = 30
    /// 남은 개수 글자가 쓰는 너비(지름의 비율).
    static let numberWidthRatio: CGFloat = 0.6
    /// 수치로는 가운데지만 눈에는 위로 떠 보여서 글자를 내리는 만큼(지름의 비율, 78 지름에서 약 1.5pt).
    static let numberDropRatio: CGFloat = 0.02
  }

  /// 머리의 추가(+) 단추. 보이는 원은 22이고 누름 영역은 바깥으로 11씩 넓혀 44까지다.
  enum AddButton {
    static let size: CGFloat = 22
    static let hitExtra: CGFloat = 11
    static let lineWidth: CGFloat = 1.5
    static let plusFontSize: CGFloat = 11
  }

  /// 중형이 비었을 때 쓰는 글자 단추("할 일 적기").
  enum WriteButton {
    static let height: CGFloat = 32
    static let lineWidth: CGFloat = 1.5
    static let fontSize: CGFloat = 12.5
  }

  /// 할 일 목록을 담는 면. 안쪽 여백은 `Large.listTopInset` 등이 정한다.
  enum ListSurface {
    static let cornerRadius: CGFloat = 12
    static let strokeWidth: CGFloat = 1
  }

  /// 목록 한 줄(체크 원과 제목)과 같은 자리에 놓이는 "+n개 더", 안내 글.
  enum TodoRow {
    /// 체크 원의 지름.
    static let checkSize: CGFloat = 16
    /// 체크 원과 제목 사이.
    static let checkGap: CGFloat = 10
    /// 제목이 시작하는 곳(줄 왼쪽에서).
    static let titleInset: CGFloat = checkSize + checkGap
    /// 안 한 줄의 테두리 원 선 굵기.
    static let checkRingLineWidth: CGFloat = 1.5
    static let checkGlyphFontSize: CGFloat = 8.5
    /// 줄 끝 카테고리 점의 지름(전체 색 모드만 그린다).
    static let dotSize: CGFloat = 6
    /// 제목과 줄 끝 점 사이 간격.
    static let dotGap: CGFloat = 8
    static let titleFontSize: CGFloat = 12.5
    static let moreFontSize: CGFloat = 11.5
    static let noteFontSize: CGFloat = 12.5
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
