import AppIntents
import SwiftUI
import ThinkTodoCore
import WidgetKit

/// 중형: 왼쪽 링 열(남은 수와 "2/5 완료"), 오른쪽에 머리(날짜와 추가 단추)와 목록 면 안의 할 일 세 줄. 치수는 `WidgetMetrics.Medium`(설계 3.2절)이 정한다.
///
/// 넘치면 세 줄 아래, 면 밖에 "+n개 더" 줄이 붙는다(대형은 마지막 줄 자리를 쓴다). 22 + 8 + 6 + 72 + 18 = 126으로 안쪽 높이에 꼭 맞는다.
/// 할 일이 없으면 머리의 추가 단추를 빼고 안내 글과 "할 일 적기" 단추 하나만 둔다.
struct TodayMediumView: View {
  private typealias Metrics = WidgetMetrics.Medium

  /// 링 아래 글 줄 높이. 빈 상태에서 글이 없어도 링 자리가 흔들리지 않게 이 높이를 항상 잡는다.
  private static let ratioHeight: CGFloat = 14

  let entry: TodayEntry
  let theme: WidgetTheme

  private var progress: TodayProgress? {
    if case .todos(let rows) = entry.content { TodayProgress(rows: rows) } else { nil }
  }

  var body: some View {
    HStack(alignment: .top, spacing: 0) {
      ringColumn
        .frame(width: Metrics.ringColumnWidth)
        .frame(maxHeight: .infinity)
      VStack(alignment: .leading, spacing: 0) {
        header
        listArea
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .padding(.leading, Metrics.columnGap)
    }
  }

  // MARK: 왼쪽

  /// 링과 그 아래 "2/5 완료". 한 요소로 읽는다.
  private var ringColumn: some View {
    VStack(spacing: 0) {
      WidgetDial(
        progress: progress, diameter: Metrics.ringSize, lineWidth: Metrics.ringLineWidth, empty: .zero, theme: theme)
      Text(ratioText)
        .font(WidgetFont.text(11.5))
        .monospacedDigit()
        .foregroundStyle(theme.textSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(height: Self.ratioHeight)
        .padding(.top, Metrics.ringTextGap)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(progress?.accessibilityLabel ?? "저장소를 열지 못했어요")
  }

  /// 할 일이 없거나 저장소를 못 열었으면 글이 없다(링 아래 자리는 그대로 둔다).
  private var ratioText: String {
    guard let progress, !progress.isEmpty else { return "" }
    return "\(progress.ratioText) 완료"
  }

  // MARK: 오른쪽

  /// "오늘 · 12.2 수"(다 끝냈으면 날짜 대신 "모두 완료")와 추가 단추. 할 일이 없을 때는 단추가 아래의 "할 일 적기"로 옮겨 가 머리에서 뺀다.
  /// 머리 글을 누르면 앱이 오늘로 열린다(`thinktodo://day/<날짜>`, 대형의 목록 머리와 같다). 추가 단추는 링크 안이 아니라 옆에 둔다.
  /// 단추의 누름 영역이 바깥으로 `hitExtra`만큼 넓으니, 링크는 그만큼 비켜서 끝나 두 누름 영역이 겹치지 않는다.
  private var header: some View {
    HStack(spacing: 0) {
      Link(destination: TodayLink.day(entry.today)) {
        HStack(spacing: 0) {
          Text(headerText)
            .font(WidgetFont.text(13, .medium))
            .foregroundStyle(theme.textPrimary)
            .lineLimit(1)
          Spacer(minLength: 0)
        }
        .frame(height: Metrics.headerHeight)
      }
      .padding(.trailing, isEmptyDay ? 0 : WidgetAddButton.hitExtra)
      if !isEmptyDay {
        WidgetAddButton(theme: theme)
      }
    }
    .frame(height: Metrics.headerHeight)
  }

  private var headerText: String {
    if progress?.isAllDone == true { return "오늘 · 모두 완료" }
    return TodayDateText.listHeader(for: entry.today, today: entry.today)
  }

  private var isEmptyDay: Bool {
    progress?.isEmpty == true
  }

  @ViewBuilder
  private var listArea: some View {
    switch entry.content {
    case .storeUnavailable:
      surface { WidgetNoteRow(text: "저장소를 열지 못했어요", height: Metrics.rowHeight, theme: theme) }
        .padding(.top, Metrics.headerGap)
    case .todos(let rows):
      if rows.isEmpty {
        VStack(alignment: .leading, spacing: DesignTokens.Space.xs) {
          WidgetNoteRow(text: "오늘은 비어 있어요.", height: Metrics.rowHeight, theme: theme)
          WidgetWriteButton(theme: theme)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
      } else {
        let slots = TodoListSlots(isDone: rows.map(\.isDone), lines: Metrics.rows, more: .extraLine)
        VStack(alignment: .leading, spacing: 0) {
          surface {
            ForEach(Array(rows.prefix(slots.visibleCount))) { row in
              WidgetTodoRow(row: row, height: Metrics.rowHeight, theme: theme)
            }
          }
          if slots.moreCount > 0 {
            // 면 밖에 있어서 면의 좌우 여백만큼 더 들어가야 위 줄 제목과 같은 자리에서 시작한다.
            WidgetMoreRow(
              count: slots.moreCount, height: Metrics.moreRowHeight, theme: theme,
              leading: WidgetTodoRow.titleInset + surfaceHorizontalInset)
          }
        }
        .padding(.top, Metrics.headerGap)
      }
    }
  }

  private var surfaceHorizontalInset: CGFloat {
    theme.isSystem ? 0 : WidgetMetrics.Large.listHorizontalInset
  }

  private func surface<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
    WidgetListSurface(theme: theme, fillsHeight: false) {
      VStack(spacing: 0) { content() }
    }
  }
}
