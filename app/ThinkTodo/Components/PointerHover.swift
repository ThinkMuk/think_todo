import SwiftUI

/// 포인터가 올라왔을 때 까는 옅은 면. 그림만 그리는 순수 뷰라 어느 플랫폼에서도 갤러리에 그릴 수 있다.
/// 색은 `Palette.raised`, 바뀔 때 0.12초(움직임 줄이기가 켜져 있으면 바로).
struct HoverFace<S: Shape>: View {
  private let shape: S
  private let isVisible: Bool
  private let color: Color

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(_ shape: S, isVisible: Bool, color: Color = DesignTokens.Palette.raised) {
    self.shape = shape
    self.isVisible = isVisible
    self.color = color
  }

  var body: some View {
    shape
      .fill(color)
      .opacity(isVisible ? 1 : 0)
      .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isVisible)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
  }
}

private struct HoverHighlight<S: Shape>: ViewModifier {
  let shape: S
  let isEnabled: Bool
  let forced: Bool
  let insets: EdgeInsets
  let color: Color

  #if os(macOS)
    @State private var isHovering = false
  #endif

  private var isVisible: Bool {
    guard isEnabled else { return false }
    #if os(macOS)
      return forced || isHovering
    #else
      return forced
    #endif
  }

  func body(content: Content) -> some View {
    #if os(macOS)
      content
        .background { face }
        .onHover { isHovering = $0 }
    #else
      // 터치에는 포인터가 없다. 갤러리가 강제로 보일 때만 그리고, 아니면 뷰를 그대로 둔다.
      if forced {
        content.background { face }
      } else {
        content
      }
    #endif
  }

  private var face: some View {
    HoverFace(shape, isVisible: isVisible, color: color).padding(insets)
  }
}

extension View {
  /// 포인터가 올라오면 `shape` 모양의 옅은 면을 뒤에 깐다(맥). iOS에는 포인터가 없어 `forced`가 아니면 아무것도 그리지 않는다.
  /// - `isEnabled`: 이미 선택 면이 있는 행처럼 호버 면이 필요 없는 때 false.
  /// - `forced`: 갤러리가 호버 상태를 정지 그림으로 보일 때 true.
  /// - `insets`: 면을 뷰 안쪽(+)이나 바깥쪽(-)으로 물린다.
  /// 면은 뒤에 깔리므로 레이아웃과 클릭 영역을 바꾸지 않는다. 클릭 영역이 좁은 뷰는 호출하는 쪽에서 `contentShape`로 넓힌다.
  func hoverHighlight<S: Shape>(
    _ shape: S, isEnabled: Bool = true, forced: Bool = false, insets: EdgeInsets = EdgeInsets(),
    color: Color = DesignTokens.Palette.raised
  ) -> some View {
    modifier(HoverHighlight(shape: shape, isEnabled: isEnabled, forced: forced, insets: insets, color: color))
  }

  /// `hoverHighlight(_:isEnabled:forced:insets:color:)`의 모서리 둥근 사각형 판. 둥글기는 `Radius.control`.
  func hoverHighlight(
    isEnabled: Bool = true, forced: Bool = false, horizontal: CGFloat = 0, vertical: CGFloat = 0,
    radius: CGFloat = DesignTokens.Radius.control, color: Color = DesignTokens.Palette.raised
  ) -> some View {
    hoverHighlight(
      RoundedRectangle(cornerRadius: radius), isEnabled: isEnabled, forced: forced,
      insets: EdgeInsets(top: vertical, leading: horizontal, bottom: vertical, trailing: horizontal), color: color)
  }
}

extension View {
  /// 포인터가 올라와 있는 동안 `isHovering`을 켠다(맥). iOS에는 포인터가 없어 뷰를 그대로 둔다.
  /// 호버로 면의 색을 바꾸는 쪽(아이콘 버튼 등)이 쓴다. 단순히 면을 까는 것은 `hoverHighlight`.
  @ViewBuilder
  func pointerHovering(_ isHovering: Binding<Bool>) -> some View {
    #if os(macOS)
      onHover { isHovering.wrappedValue = $0 }
    #else
      self
    #endif
  }
}
