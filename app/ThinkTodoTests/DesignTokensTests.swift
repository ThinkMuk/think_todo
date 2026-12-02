import SwiftUI
import Testing

@testable import ThinkTodo

@Suite struct DesignTokensTests {
  @Test func parsesUppercaseHex() {
    #expect(DesignTokens.rgb(fromHex: "#56CCF2") == 0x56CCF2)
  }

  /// 팔레트에 없는 색과 소문자도 그대로 읽는다.
  @Test func parsesLowercaseHexOutsidePalette() {
    #expect(DesignTokens.rgb(fromHex: "#1a2b3c") == 0x1A2B3C)
  }

  @Test func rejectsAnythingButSixDigitHashHex() {
    #expect(DesignTokens.rgb(fromHex: "56CCF2") == nil)
    #expect(DesignTokens.rgb(fromHex: "#FFF") == nil)
    #expect(DesignTokens.rgb(fromHex: "#GGGGGG") == nil)
    #expect(DesignTokens.rgb(fromHex: "") == nil)
    #expect(DesignTokens.rgb(fromHex: "#AABBCCDD") == nil)
  }

  /// 부호나 전각 숫자는 16진수로 치지 않는다(`UInt32(_, radix:)`나 `hexDigitValue`는 받아 준다).
  @Test func rejectsSignedAndFullwidthDigits() {
    #expect(DesignTokens.rgb(fromHex: "#+12345") == nil)
    #expect(DesignTokens.rgb(fromHex: "#１２３４５６") == nil)
  }

  @Test func uncategorizedKeepsItsStoredValue() {
    #expect(DesignTokens.Palette.Hex.uncategorized == 0x8E8E93)
    #expect(
      DesignTokens.Palette.uncategorized
        == Color(.sRGB, red: 0x8E / 255.0, green: 0x8E / 255.0, blue: 0x93 / 255.0, opacity: 1))
  }

  @Test func categoryMarkColorFallsBackToUncategorizedWhenMissingOrUnparsable() {
    #expect(DesignTokens.categoryMarkColor(forHex: nil) == DesignTokens.Palette.uncategorized)
    #expect(DesignTokens.categoryMarkColor(forHex: "not-a-color") == DesignTokens.Palette.uncategorized)
  }

  /// 팔레트에 없는 색도 폴백이 아니라 저장된 값에서 나온 색으로 그린다. 대소문자는 가리지 않는다.
  @Test func categoryMarkColorDrawsStoredHexEvenOutsidePalette() {
    #expect(DesignTokens.categoryMarkColor(forHex: "#1A2B3C") != DesignTokens.Palette.uncategorized)
    #expect(DesignTokens.categoryMarkColor(forHex: "#1a2b3c") == DesignTokens.categoryMarkColor(forHex: "#1A2B3C"))
  }

  // MARK: 밀도

  private func values(_ density: DesignTokens.Density) -> [CGFloat] {
    [
      density.controlLarge, density.controlMedium, density.controlCompact, density.inputBar,
      density.hitTarget, density.rowMin, density.check,
    ]
  }

  /// iOS 화면은 한 픽셀도 달라지면 안 되므로 터치 값은 지금 값 그대로다.
  @Test func touchDensityKeepsTheShippedValues() {
    #expect(values(.touch) == [54, 44, 36, 48, 44, 56, 26])
  }

  /// 설계 5.4: 글자가 커지는 만큼 맥의 줄과 단추도 올린다.
  @Test func pointerDensityValues() {
    #expect(values(.pointer) == [38, 32, 28, 44, 32, 44, 22])
    #expect(DesignTokens.Density.pointer.iconGlyph == 14)
    #expect(DesignTokens.Density.pointer.rowInset == 6)
  }

  /// 맥 값에서 이어지는 치수. 입력 캡슐 안 오른쪽 여백은 (44 − 32) / 2 = 6이다(설계 1.2).
  @Test func pointerDerivedValues() {
    let pointer = DesignTokens.Density.pointer
    #expect(pointer.quickAddTrailingInset == 6)
    #expect(pointer.iconTrailingBleed == 9)
    #expect(pointer.swatch == 20)
    #expect(pointer.swatchGlyph == 11)
  }

  /// 터치 값에서 계산하는 값은 예전에 글자로 박아 두었던 숫자와 같다.
  @Test func touchDerivedValuesEqualTheOldLiterals() {
    let touch = DesignTokens.Density.touch
    #expect(touch.quickAddTrailingInset == 2)
    #expect(touch.iconTrailingBleed == 14)
    #expect(touch.checkStroke == 2.0)
    #expect(touch.swatch == 28)
    #expect(touch.swatchGlyph == 13)
    #expect(touch.iconGlyph == 16)
    #expect(touch.rowInset == 8)
  }

  @Test func pointerHitTargetIsAtLeast30() {
    #expect(DesignTokens.Density.pointer.hitTarget >= 30)
  }

  @Test func pointerValuesNeverExceedTouchValues() {
    for (pointer, touch) in zip(values(.pointer), values(.touch)) {
      #expect(pointer <= touch)
    }
    #expect(DesignTokens.Density.pointer.iconGlyph <= DesignTokens.Density.touch.iconGlyph)
    #expect(DesignTokens.Density.pointer.rowInset <= DesignTokens.Density.touch.rowInset)
  }

  /// 체크 원은 클릭 영역 안에 들어가고, 작은 컨트롤은 입력 줄보다 낮다.
  @Test(arguments: [DesignTokens.Density.touch, DesignTokens.Density.pointer])
  func densityKeepsItsInternalOrder(_ density: DesignTokens.Density) {
    #expect(density.check < density.hitTarget)
    #expect(density.controlCompact <= density.inputBar)
    #expect(density.controlCompact <= density.hitTarget)
    #expect(density.swatch < density.controlCompact)
  }

  /// 맥 목록 행은 클릭 영역에 위아래 여백을 더한 높이가 `rowMin`과 맞아 `rowMin`이 헛돌지 않는다.
  @Test func pointerRowHeightMatchesRowMin() {
    let pointer = DesignTokens.Density.pointer
    #expect(pointer.hitTarget + 2 * pointer.rowInset == pointer.rowMin)
  }

  /// `Size`는 지금 플랫폼의 밀도를 그대로 되돌린다.
  @Test func sizeForwardsToTheCurrentDensity() {
    let current = DesignTokens.Density.current
    #if os(macOS)
      #expect(current == .pointer)
    #else
      #expect(current == .touch)
    #endif
    typealias Size = DesignTokens.Size
    #expect(
      [
        Size.controlLarge, Size.controlMedium, Size.controlCompact, Size.inputBar, Size.hitTarget, Size.rowMin,
        Size.check,
      ] == values(current))
    #expect(Size.iconGlyph == current.iconGlyph)
  }

  // MARK: 글자

  #if os(macOS)
    /// 설계 5.1: 맥은 시스템 text style 대신 크기를 박는다. 굵기와 design은 iOS 정의와 같다.
    @Test func macTypographyUsesFixedSizes() {
      typealias T = DesignTokens.Typography
      #expect(T.display == Font.system(size: 28, weight: .bold))
      #expect(T.number == Font.system(size: 24, weight: .bold, design: .rounded))
      #expect(T.title == Font.system(size: 20, weight: .bold))
      #expect(T.lead == Font.system(size: 16))
      #expect(T.leadStrong == Font.system(size: 16, weight: .bold))
      #expect(T.heading == Font.system(size: 15, weight: .bold))
      #expect(T.body == Font.system(size: 14))
      #expect(T.bodyStrong == Font.system(size: 14, weight: .semibold))
      #expect(T.label == Font.system(size: 13, weight: .semibold))
      #expect(T.caption == Font.system(size: 12))
      #expect(T.micro == Font.system(size: 11, weight: .semibold))
    }

    /// 토큰을 거치지 않는 자리의 글자: 맥은 박은 크기, 굵기와 design은 그대로 넘긴다.
    @Test func fixedOnMacUsesTheGivenSize() {
      typealias T = DesignTokens.Typography
      #expect(T.fixedOnMac(.callout, size: 14) == Font.system(size: 14))
      #expect(T.fixedOnMac(.caption2, size: 11, weight: .medium) == Font.system(size: 11, weight: .medium))
      #expect(
        T.fixedOnMac(.body, size: 14, weight: .bold, design: .rounded)
          == Font.system(size: 14, weight: .bold, design: .rounded))
    }
  #endif
}
