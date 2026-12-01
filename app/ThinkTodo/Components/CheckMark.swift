import SwiftUI

/// 체크 표시(보기만). 미완료: lineStrong 원 테두리(지름 26에서 2pt). 완료: 채운 원 + canvas 색 체크. 지름 Size.check.
/// `colorHex`가 있으면 완료 원을 `categoryMarkColor`로, 없으면 `Palette.done`으로 칠한다.
/// `background`는 체크가 놓인 면의 색이며, 카테고리 색이 그 면 위에서 3:1이 되게 보정하는 기준이다(기본은 surface 카드).
struct CheckMark: View {
  private let isDone: Bool
  private let colorHex: String?
  private let background: UInt32

  init(isDone: Bool, colorHex: String? = nil, background: UInt32 = DesignTokens.Palette.Hex.surface) {
    self.isDone = isDone
    self.colorHex = colorHex
    self.background = background
  }

  private var fill: Color {
    colorHex == nil ? DesignTokens.Palette.done : DesignTokens.categoryMarkColor(forHex: colorHex, on: background)
  }

  var body: some View {
    ZStack {
      if isDone {
        Circle().fill(fill)
        // 글자 크기가 아니라 원 지름에 비례해 그린다.
        Image(systemName: "checkmark")
          .resizable()
          .scaledToFit()
          .fontWeight(.bold)
          .foregroundStyle(DesignTokens.Palette.canvas)
          .frame(width: DesignTokens.Size.check * 0.46, height: DesignTokens.Size.check * 0.46)
      } else {
        Circle().strokeBorder(DesignTokens.Palette.lineStrong, lineWidth: DesignTokens.Density.current.checkStroke)
      }
    }
    .frame(width: DesignTokens.Size.check, height: DesignTokens.Size.check)
    .accessibilityLabel(isDone ? "완료" : "미완료")
  }
}

/// 누를 수 있는 체크. 터치 영역 44(맥 30). 접근성 레이블 "완료로 표시" / "완료 취소".
struct CheckToggle: View {
  private let isDone: Bool
  private let colorHex: String?
  private let background: UInt32
  private let action: () -> Void

  init(
    isDone: Bool, colorHex: String? = nil, background: UInt32 = DesignTokens.Palette.Hex.surface,
    action: @escaping () -> Void
  ) {
    self.isDone = isDone
    self.colorHex = colorHex
    self.background = background
    self.action = action
  }

  var body: some View {
    Button(action: action) {
      CheckMark(isDone: isDone, colorHex: colorHex, background: background)
        .frame(width: DesignTokens.Size.hitTarget, height: DesignTokens.Size.hitTarget)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(isDone ? "완료 취소" : "완료로 표시")
  }
}

/// 메모 있음 표시. "note.text", textMuted, 접근성 "메모 있음".
struct MemoIndicator: View {
  init() {}

  var body: some View {
    Image(systemName: "note.text")
      .font(DesignTokens.Typography.caption)
      .foregroundStyle(DesignTokens.Palette.textMuted)
      .accessibilityLabel("메모 있음")
  }
}
