import SwiftUI
import ThinkTodoCore

/// 브리핑 행의 오른쪽 끝 보조 글자: 밀린 일의 날짜와 카테고리 이름. 둘 다 없으면 보이지 않는다.
struct BriefingRowDetail: Equatable {
  /// 밀린 일만 있다. 오늘 할 일은 nil.
  let date: CalendarDate?
  /// 미분류면 nil.
  let categoryName: String?

  /// 날짜 부분("11/29"). 월·일은 0을 채우지 않는다. 날짜가 없으면 nil.
  var dateText: String? {
    date.map { "\($0.month)/\($0.day)" }
  }

  /// 보이는 글자: "11/29 · Dev", "11/29", "Dev", "".
  var text: String {
    [dateText, categoryName].compactMap { $0 }.joined(separator: " · ")
  }

  /// 읽는 글자: "11월 29일, Dev", "11월 29일", "Dev", "".
  var accessibilityText: String {
    let spokenDate = date.map { "\($0.month)월 \($0.day)일" }
    return [spokenDate, categoryName].compactMap { $0 }.joined(separator: ", ")
  }
}

/// 오늘 탭의 할 일 한 줄(canvas 위). 왼쪽 체크, 제목 한 줄(넘치면 말줄임), 메모 표시, 오른쪽 끝 보조 글자.
/// 큰 글자 크기에서는 보조 글자가 제목 아래 줄로 내려간다. 완료된 제목은 `TodoRow`와 같이 `textSecondary`에 취소선이다.
/// 누르기(상세로 가기)는 목록이 건다. 이 행은 체크만 직접 받는다.
struct BriefingRow: View {
  let title: String
  let isDone: Bool
  let hasMemo: Bool
  /// 그 할 일이 속한 카테고리의 색(없으면 미분류 색).
  let colorHex: String?
  let detail: BriefingRowDetail
  var isSelected = false
  let onToggle: () -> Void

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  init(
    title: String, isDone: Bool, hasMemo: Bool, colorHex: String?, detail: BriefingRowDetail,
    isSelected: Bool = false, onToggle: @escaping () -> Void
  ) {
    self.title = title
    self.isDone = isDone
    self.hasMemo = hasMemo
    self.colorHex = colorHex
    self.detail = detail
    self.isSelected = isSelected
    self.onToggle = onToggle
  }

  /// 체크와 색 점이 놓이는 면. 선택된 행은 selectedFill 위에 놓인다.
  private var background: UInt32 {
    isSelected ? DesignTokens.Palette.Hex.selectedFill : DesignTokens.Palette.Hex.canvas
  }

  private var showsDetail: Bool { !detail.text.isEmpty }

  private var stacksDetail: Bool { dynamicTypeSize.isAccessibilitySize }

  var body: some View {
    ListRowFrame(isSelected: isSelected) {
      CheckToggle(isDone: isDone, colorHex: colorHex, background: background, action: onToggle)
    } content: {
      if stacksDetail && showsDetail {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
          titleLine
          detailLabel
        }
      } else {
        titleLine
      }
    } trailing: {
      if !stacksDetail && showsDetail { detailLabel }
    }
  }

  private var titleLine: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      Text(title)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(isDone ? DesignTokens.Palette.textSecondary : DesignTokens.Palette.textPrimary)
        .strikethrough(isDone)
        .lineLimit(1)
      if hasMemo { MemoIndicator() }
    }
  }

  /// `11/29 · ● Dev`. 색 점은 카테고리 이름 앞에만 붙고 읽지 않는다(읽는 글자는 `accessibilityText`).
  private var detailLabel: some View {
    HStack(spacing: DesignTokens.Space.xxs) {
      if let dateText = detail.dateText {
        Text(dateText).monospacedDigit()
      }
      if detail.dateText != nil && detail.categoryName != nil {
        Text("·")
      }
      if let categoryName = detail.categoryName {
        Circle()
          .fill(DesignTokens.categoryMarkColor(forHex: colorHex, on: background))
          .frame(width: 8, height: 8)
        Text(categoryName).lineLimit(1)
      }
    }
    .font(DesignTokens.Typography.label)
    .foregroundStyle(DesignTokens.Palette.textSecondary)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(detail.accessibilityText)
  }
}
