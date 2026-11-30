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

  @Test func categoryColorFallsBackToUncategorizedWhenMissingOrUnparsable() {
    #expect(DesignTokens.categoryColor(forHex: nil) == DesignTokens.uncategorized)
    #expect(DesignTokens.categoryColor(forHex: "not-a-color") == DesignTokens.uncategorized)
  }

  /// 팔레트에 없는 색도 저장된 값 그대로 그린다.
  @Test func categoryColorDrawsStoredHexEvenOutsidePalette() {
    #expect(DesignTokens.categoryColor(forHex: "#1A2B3C") != DesignTokens.uncategorized)
    #expect(DesignTokens.categoryColor(forHex: "#1a2b3c") == DesignTokens.categoryColor(forHex: "#1A2B3C"))
  }
}
