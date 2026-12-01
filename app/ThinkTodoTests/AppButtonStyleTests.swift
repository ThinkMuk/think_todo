import SwiftUI
import Testing

@testable import ThinkTodo

/// 눌림 견본과 실제 버튼이 함께 쓰는 순수 함수 `AppButtonStyle.appearance`의 값을 고정한다.
@Suite struct AppButtonStyleTests {
  typealias Palette = DesignTokens.Palette
  typealias Kind = AppButtonStyle.Kind

  private func appearance(_ kind: Kind, pressed: Bool = false, enabled: Bool = true) -> AppButtonStyle.Appearance {
    AppButtonStyle.appearance(kind: kind, isPressed: pressed, isEnabled: enabled)
  }

  @Test func primaryUsesBrandAndPressedBrand() {
    #expect(appearance(.primary) == .init(foreground: Palette.onBrand, background: Palette.brand, opacity: 1))
    #expect(
      appearance(.primary, pressed: true)
        == .init(foreground: Palette.onBrand, background: Palette.brandPressed, opacity: 1))
  }

  @Test func disabledPrimaryIsMutedOnRaisedWithoutFading() {
    #expect(
      appearance(.primary, enabled: false)
        == .init(foreground: Palette.textMuted, background: Palette.raised, opacity: 1))
    // 비활성이면 눌려도 색이 바뀌지 않는다.
    #expect(appearance(.primary, pressed: true, enabled: false) == appearance(.primary, enabled: false))
  }

  @Test func secondaryAndDestructiveSwitchToPressedSoftColors() {
    #expect(appearance(.secondary).background == Palette.brandSoft)
    #expect(appearance(.secondary, pressed: true).background == Palette.brandSoftPressed)
    #expect(appearance(.destructive).background == Palette.dangerSoft)
    #expect(appearance(.destructive, pressed: true).background == Palette.dangerSoftPressed)
    #expect(appearance(.destructive).foreground == Palette.danger)
  }

  @Test func plainShowsPressThroughOpacity() {
    #expect(appearance(.plain).background == Color.clear)
    #expect(appearance(.plain).opacity == 1)
    #expect(appearance(.plain, pressed: true).opacity == 0.6)
  }

  /// 비활성 보조·글자·삭제 버튼은 흐리게(투명도) 하지 않고 글자만 textMuted로 바꾼다. 면은 자기 것을 그대로 둔다.
  @Test(arguments: [
    (Kind.secondary, Palette.brandSoft), (Kind.plain, Color.clear), (Kind.destructive, Palette.dangerSoft),
  ])
  func disabledNonPrimaryMutesTextAndKeepsItsFace(_ kind: Kind, _ face: Color) {
    #expect(appearance(kind, enabled: false) == .init(foreground: Palette.textMuted, background: face, opacity: 1))
    // 비활성이면 눌려도 바뀌지 않는다.
    #expect(appearance(kind, pressed: true, enabled: false) == appearance(kind, enabled: false))
  }
}
