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
}
