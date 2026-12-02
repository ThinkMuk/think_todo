import AppIntents
import SwiftUI
import ThinkTodoCore
import WidgetKit

// 대형·중형·소형이 함께 쓰는 조각들. 색과 면은 모두 `WidgetTheme`에서 받는다(스타일 둘과 시스템 모드가 여기서 갈린다).

/// 위젯 글꼴. 홈 화면 위젯은 칸 크기가 정해져 있어 고정 크기를 쓰고, 굵기는 보통과 중간(오늘 숫자만 조금 더 굵게)만 쓴다.
enum WidgetFont {
  static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
    .system(size: size, weight: weight)
  }

  static func number(_ size: CGFloat) -> Font {
    .system(size: size, weight: .regular, design: .rounded)
  }
}

// MARK: - 링

/// 진행 링. 전체 색에서는 앱 달력과 같은 카테고리 색 그라디언트(`DayProgressRing`), 시스템 모드에서는 한 색이다(설계 4.3):
/// 끝낸 몫은 불투명 100%(`widgetAccentable`), 남은 몫(트랙)은 25%.
/// 바깥 지름은 놓인 틀의 크기와 같다(선 굵기의 절반만큼 안으로 들인다).
struct WidgetRing: View {
  let progress: DayProgress?
  let lineWidth: CGFloat
  let theme: WidgetTheme

  var body: some View {
    if theme.isSystem {
      ZStack {
        Circle().stroke(theme.ringTrack, lineWidth: lineWidth)
        if let progress, progress.total > 0, progress.done > 0 {
          Circle()
            .trim(from: 0, to: Double(progress.done) / Double(progress.total))
            .stroke(Color.white, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .widgetAccentable()
        }
      }
      .padding(lineWidth / 2)
    } else {
      DayProgressRing(
        progress: progress, lineWidth: lineWidth, background: theme.markBackground, track: theme.ringTrack)
    }
  }
}

/// 링 안에 그리는 체크와 플러스. 좌표는 78(`WidgetMetrics.Dial.referenceDiameter`) 한 변의 정사각형 기준이고 그린 크기에 맞춰 늘고 준다.
enum RingGlyph {
  static let check = Glyph { s in
    var path = Path()
    path.move(to: CGPoint(x: 28 * s, y: 40 * s))
    path.addLine(to: CGPoint(x: 36 * s, y: 48 * s))
    path.addLine(to: CGPoint(x: 51 * s, y: 31 * s))
    return path
  }

  static let plus = Glyph { s in
    var path = Path()
    path.move(to: CGPoint(x: 39 * s, y: 30 * s))
    path.addLine(to: CGPoint(x: 39 * s, y: 48 * s))
    path.move(to: CGPoint(x: 30 * s, y: 39 * s))
    path.addLine(to: CGPoint(x: 48 * s, y: 39 * s))
    return path
  }

  struct Glyph: Shape {
    let build: @Sendable (_ scale: CGFloat) -> Path

    func path(in rect: CGRect) -> Path {
      build(min(rect.width, rect.height) / WidgetMetrics.Dial.referenceDiameter)
    }
  }
}

/// 링과 가운데 내용. 가운데는 남은 개수, 다 하면 체크, 비었으면 `empty`가 정하는 것(0 또는 더하기).
/// `progress`가 nil이면 저장소를 못 연 것이라 트랙만 그린다. 숫자는 지름에 비례하는 고정 크기 글자다.
struct WidgetDial: View {
  private typealias Metrics = WidgetMetrics.Dial

  /// 할 일이 하나도 없을 때 가운데에 그리는 것. 중형은 0, 소형은 더하기다.
  enum Empty {
    case zero
    case plus
  }

  let progress: TodayProgress?
  let diameter: CGFloat
  let lineWidth: CGFloat
  let empty: Empty
  let theme: WidgetTheme

  var body: some View {
    ZStack {
      WidgetRing(progress: progress?.dayProgress, lineWidth: lineWidth, theme: theme)
      center
    }
    .frame(width: diameter, height: diameter)
  }

  @ViewBuilder
  private var center: some View {
    if let progress {
      if progress.isAllDone {
        RingGlyph.check
          .stroke(theme.doneGlyph, style: StrokeStyle(lineWidth: diameter * Metrics.checkLineWidth / Metrics.referenceDiameter, lineCap: .round, lineJoin: .round))
          .widgetAccentable()
      } else if progress.isEmpty && empty == .plus {
        RingGlyph.plus
          .stroke(theme.textSecondary, style: StrokeStyle(lineWidth: diameter * Metrics.plusLineWidth / Metrics.referenceDiameter, lineCap: .round))
      } else {
        Text("\(progress.remaining)")
          .font(WidgetFont.number(diameter * Metrics.numberFontSize / Metrics.referenceDiameter))
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.5)
          .foregroundStyle(theme.textPrimary)
          .frame(width: diameter * Metrics.numberWidthRatio)
          // 수치로는 가운데지만 눈에는 위로 떠 보여서 지름의 2%만큼 내린다(78 지름에서 약 1.5pt).
          .offset(y: diameter * Metrics.numberDropRatio)
      }
    }
  }
}

// MARK: - 추가 단추

/// 머리의 추가(+) 단추. 누르면 앱이 열려 빠른 메모가 뜬다(`thinktodo://add`).
/// 보이는 원은 22이고 누름 영역은 44까지 넓힌다(바깥으로 11씩). 넓힌 만큼 자리를 차지하지는 않는다.
struct WidgetAddButton: View {
  private typealias Metrics = WidgetMetrics.AddButton

  let theme: WidgetTheme

  var body: some View {
    Link(destination: TodayLink.add) {
      glyph
        .frame(width: Metrics.size, height: Metrics.size)
        .padding(Metrics.hitExtra)
        .contentShape(Rectangle())
        .padding(-Metrics.hitExtra)
    }
    .accessibilityLabel("할 일 추가")
  }

  @ViewBuilder
  private var glyph: some View {
    if theme.isSystem {
      // 선으로 그린 원과 더하기. `widgetAccentable`을 붙여 틴트를 받게 한다.
      Circle()
        .strokeBorder(Color.white, lineWidth: Metrics.lineWidth)
        .overlay {
          Image(systemName: "plus")
            .font(.system(size: Metrics.plusFontSize, weight: .medium))
            .foregroundStyle(theme.addGlyph)
        }
        .widgetAccentable()
    } else {
      Circle()
        .fill(theme.addFill)
        .overlay {
          Image(systemName: "plus")
            .font(.system(size: Metrics.plusFontSize, weight: .medium))
            .foregroundStyle(theme.addGlyph)
        }
    }
  }
}

/// 중형이 비었을 때 쓰는 글자 단추("할 일 적기"). 머리의 추가 단추를 빼고 이것 하나만 둔다.
struct WidgetWriteButton: View {
  private typealias Metrics = WidgetMetrics.WriteButton

  let theme: WidgetTheme

  var body: some View {
    Link(destination: TodayLink.add) {
      Text("할 일 적기")
        .font(WidgetFont.text(Metrics.fontSize, .medium))
        .foregroundStyle(theme.addGlyph)
        .padding(.horizontal, DesignTokens.Space.md)
        .frame(height: Metrics.height)
        .background {
          if theme.isSystem {
            Capsule().strokeBorder(Color.white, lineWidth: Metrics.lineWidth)
          } else {
            Capsule().fill(theme.addFill)
          }
        }
        .widgetAccentable(theme.isSystem)
    }
  }
}

// MARK: - 목록

/// 할 일 목록을 담는 면. 시스템 모드는 면을 그리지 않고 좌우 안쪽 여백도 0이다(설계 3.4절).
/// `fillsHeight`가 켜져 있으면 받은 높이를 다 쓰고 내용은 그 안에서 세로 가운데에 놓인다.
struct WidgetListSurface<Content: View>: View {
  private typealias Metrics = WidgetMetrics.ListSurface

  let theme: WidgetTheme
  let fillsHeight: Bool
  @ViewBuilder let content: Content

  var body: some View {
    content
      .padding(.vertical, WidgetMetrics.Large.listTopInset)
      .padding(.horizontal, theme.isSystem ? 0 : WidgetMetrics.Large.listHorizontalInset)
      .frame(maxWidth: .infinity, maxHeight: fillsHeight ? .infinity : nil)
      .background { surface }
  }

  @ViewBuilder
  private var surface: some View {
    if let fill = theme.listFill {
      RoundedRectangle(cornerRadius: Metrics.cornerRadius, style: .continuous)
        .fill(fill)
        .overlay {
          if let stroke = theme.listStroke {
            RoundedRectangle(cornerRadius: Metrics.cornerRadius, style: .continuous)
              .strokeBorder(stroke, lineWidth: Metrics.strokeWidth)
          }
        }
    }
  }
}

/// 목록 한 줄: 체크 원(누르면 완료 ↔ 되돌림)과 제목. 체크 버튼은 체크 원과 제목 앞 간격, 줄 높이 전체를 누를 수 있다.
struct WidgetTodoRow: View {
  private typealias Metrics = WidgetMetrics.TodoRow

  let row: TodayEntry.Row
  let height: CGFloat
  let theme: WidgetTheme

  var body: some View {
    HStack(spacing: 0) {
      Button(intent: ToggleTodoIntent(todoID: row.id, isDone: !row.isDone)) {
        check
          .frame(width: Metrics.titleInset, height: height, alignment: .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      // 제목을 붙여 읽는다(아래 제목 글자는 숨긴다). 앱의 체크와 같은 말을 쓴다.
      .accessibilityLabel("\(row.title), \(row.isDone ? "완료 취소" : "완료로 표시")")
      Text(row.title)
        .font(WidgetFont.text(Metrics.titleFontSize))
        .lineLimit(1)
        .strikethrough(row.isDone)
        .foregroundStyle(row.isDone ? theme.textMuted : theme.textPrimary)
        .accessibilityHidden(true)
      Spacer(minLength: 0)
      if let dot = theme.categoryDotColor(forHex: row.colorHex) {
        Circle()
          .fill(dot)
          .frame(width: Metrics.dotSize, height: Metrics.dotSize)
          .padding(.leading, Metrics.dotGap)
          // 색 점은 읽지 않는다(체크 버튼의 말에 제목이 들어 있다).
          .accessibilityHidden(true)
      }
    }
    .frame(height: height)
  }

  /// 안 한 것: 중립색 테두리 원(1.5). 끝낸 것: 초록 채운 원과 그 안의 체크. 카테고리 색은 줄 끝의 점이 맡는다(설계 4.3).
  /// 시스템 모드는 한 색이고 틴트를 받는다.
  /// 시스템 모드에서는 원과 체크가 한 틴트로 칠해져 체크가 원에 묻히므로, 체크를 원에서 도려낸다.
  /// 원과 도려낸 체크를 `compositingGroup`으로 한 장으로 묶은 것이 틴트를 받는다. 전체 색 모드는 그대로 그린다.
  @ViewBuilder
  private var check: some View {
    if theme.isSystem {
      checkContent.compositingGroup().widgetAccentable()
    } else {
      checkContent
    }
  }

  private var checkContent: some View {
    ZStack {
      if row.isDone {
        Circle().fill(theme.checkFill)
        checkGlyph
      } else {
        Circle().strokeBorder(theme.checkRing, lineWidth: Metrics.checkRingLineWidth)
      }
    }
    .frame(width: Metrics.checkSize, height: Metrics.checkSize)
  }

  /// 원 안의 체크. 시스템 모드에서는 색을 칠하지 않고 아래 원을 지운다(`destinationOut`).
  @ViewBuilder
  private var checkGlyph: some View {
    let mark = Image(systemName: "checkmark")
      .font(.system(size: Metrics.checkGlyphFontSize, weight: .medium))
      .foregroundStyle(theme.checkGlyph)
    if theme.isSystem {
      mark.blendMode(.destinationOut)
    } else {
      mark
    }
  }
}

/// 넘친 할 일을 알리는 "+n개 더" 줄. 제목과 같은 자리에서 시작한다.
struct WidgetMoreRow: View {
  let count: Int
  let height: CGFloat
  let theme: WidgetTheme
  /// 줄 왼쪽에서 글자까지의 거리. 면 안에 있으면 `titleInset`, 면 밖(중형)에 있으면 면의 좌우 여백이 더 든다.
  var leading: CGFloat = WidgetMetrics.TodoRow.titleInset

  var body: some View {
    Text(TodoListSlots.moreText(count))
      .font(WidgetFont.text(WidgetMetrics.TodoRow.moreFontSize))
      .foregroundStyle(theme.textMuted)
      .lineLimit(1)
      .padding(.leading, leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .frame(height: height)
  }
}

/// 목록 자리에 한 줄 안내 글을 둘 때(할 일이 없거나 저장소를 못 열었을 때).
struct WidgetNoteRow: View {
  let text: String
  let height: CGFloat
  let theme: WidgetTheme

  var body: some View {
    Text(text)
      .font(WidgetFont.text(WidgetMetrics.TodoRow.noteFontSize))
      .foregroundStyle(theme.textSecondary)
      .lineLimit(1)
      .minimumScaleFactor(0.85)
      .frame(maxWidth: .infinity, alignment: .leading)
      .frame(height: height)
  }
}
