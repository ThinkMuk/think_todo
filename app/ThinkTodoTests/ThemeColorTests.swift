import SwiftUI
import Testing

@testable import ThinkTodo

@Suite struct ThemeColorTests {
  typealias Hex = DesignTokens.Palette.Hex
  typealias ColorMath = DesignTokens.ColorMath

  /// 글자·아이콘이 바탕 위에서 `minimum` 이상의 대비를 가져야 하는 짝.
  struct Pairing: Sendable, CustomTestStringConvertible {
    let name: String
    let foreground: UInt32
    let background: UInt32
    let minimum: Double

    var testDescription: String { name }
  }

  private static let backgrounds: [(name: String, value: UInt32)] = [
    ("canvas", Hex.canvas), ("surface", Hex.surface), ("raised", Hex.raised),
  ]

  /// 점·링이 놓이는 면.
  struct Background: Sendable, CustomTestStringConvertible {
    let name: String
    let value: UInt32

    var testDescription: String { name }
  }

  static let markBackgrounds: [Background] = [
    Background(name: "canvas", value: Hex.canvas), Background(name: "surface", value: Hex.surface),
    Background(name: "selectedFill", value: Hex.selectedFill),
  ]

  /// 팔레트 표의 대비를 고정한다. 값을 바꾸다 기준이 깨지면 여기서 걸린다.
  static let legiblePairings: [Pairing] = {
    var pairings: [Pairing] = []
    let texts: [(String, UInt32)] = [
      ("textPrimary", Hex.textPrimary), ("textSecondary", Hex.textSecondary),
      ("textMuted", Hex.textMuted), ("brandBright", Hex.brandBright),
      ("highlight", Hex.highlight), ("danger", Hex.danger),
    ]
    for (textName, text) in texts {
      for (backgroundName, background) in backgrounds {
        pairings.append(Pairing(name: "\(textName) on \(backgroundName)", foreground: text, background: background, minimum: 4.5))
      }
    }
    for (backgroundName, background) in backgrounds {
      pairings.append(Pairing(name: "lineStrong on \(backgroundName)", foreground: Hex.lineStrong, background: background, minimum: 3))
    }
    pairings += [
      Pairing(name: "onBrand on brand", foreground: Hex.onBrand, background: Hex.brand, minimum: 4.5),
      Pairing(name: "onBrand on brandPressed", foreground: Hex.onBrand, background: Hex.brandPressed, minimum: 4.5),
      Pairing(name: "brandBright on brandSoft", foreground: Hex.brandBright, background: Hex.brandSoft, minimum: 4.5),
      Pairing(name: "brandBright on brandSoftPressed", foreground: Hex.brandBright, background: Hex.brandSoftPressed, minimum: 4.5),
      Pairing(name: "brandBright on selectedFill", foreground: Hex.brandBright, background: Hex.selectedFill, minimum: 4.5),
      Pairing(name: "textSecondary on selectedFill", foreground: Hex.textSecondary, background: Hex.selectedFill, minimum: 4.5),
      Pairing(name: "danger on dangerSoft", foreground: Hex.danger, background: Hex.dangerSoft, minimum: 4.5),
      // 비활성 보조·삭제 버튼의 글자.
      Pairing(name: "textMuted on brandSoft", foreground: Hex.textMuted, background: Hex.brandSoft, minimum: 4.5),
      Pairing(name: "textMuted on dangerSoft", foreground: Hex.textMuted, background: Hex.dangerSoft, minimum: 4.5),
      Pairing(name: "onHighlight on highlight", foreground: Hex.onHighlight, background: Hex.highlight, minimum: 4.5),
    ]
    return pairings
  }()

  // MARK: contrastRatio

  @Test func blackOnWhiteIs21() {
    #expect(abs(ColorMath.contrastRatio(0xFFFFFF, 0x000000) - 21) < 0.01)
  }

  @Test func sameColorIs1() {
    #expect(ColorMath.contrastRatio(0x43654B, 0x43654B) == 1)
    #expect(ColorMath.contrastRatio(0x000000, 0x000000) == 1)
  }

  @Test func contrastIsSymmetric() {
    #expect(ColorMath.contrastRatio(Hex.brand, Hex.canvas) == ColorMath.contrastRatio(Hex.canvas, Hex.brand))
  }

  // MARK: 팔레트 대비

  @Test(arguments: ThemeColorTests.legiblePairings)
  func paletteContrast(pairing: Pairing) {
    let ratio = ColorMath.contrastRatio(pairing.foreground, pairing.background)
    #expect(ratio >= pairing.minimum, "\(pairing.name): \(ratio)")
  }

  /// 대표색은 다크 바탕에서 글자로 쓰기엔 모자라다. 꽉 찬 면에만 쓰는 이유를 남긴다.
  @Test func brandIsTooDimForTextOnCanvas() {
    #expect(ColorMath.contrastRatio(Hex.brand, Hex.canvas) < 4.5)
  }

  @Test func doneAndNavTintFollowBrandBright() {
    #expect(Hex.done == Hex.brandBright)
    #expect(DesignTokens.Palette.done == DesignTokens.Palette.brandBright)
    #expect(DesignTokens.Palette.navTint == DesignTokens.Palette.brandBright)
  }

  // MARK: legible

  /// 채널마다 0x00...0xFF를 0x11 간격으로 고른 4096색 전부가 기준을 넘는다.
  @Test func everyGridColorBecomesLegible() {
    var failures: [String] = []
    for red in stride(from: 0, through: 0xFF, by: 0x11) {
      for green in stride(from: 0, through: 0xFF, by: 0x11) {
        for blue in stride(from: 0, through: 0xFF, by: 0x11) {
          let rgb = UInt32(red << 16 | green << 8 | blue)
          for (name, background) in Self.backgrounds.prefix(2) {
            let result = ColorMath.legible(rgb, on: background)
            let ratio = ColorMath.contrastRatio(result, background)
            if ratio < 4.5 { failures.append("\(String(rgb, radix: 16)) on \(name): \(ratio)") }
          }
        }
      }
    }
    #expect(failures.isEmpty, "\(failures.count)개 실패, 처음 몇 개: \(failures.prefix(5))")
  }

  /// 글자가 아닌 표시용 기준(3:1)도 격자 전부가 넘는다.
  @Test func everyGridColorReachesThreeToOne() {
    var failures: [String] = []
    for red in stride(from: 0, through: 0xFF, by: 0x11) {
      for green in stride(from: 0, through: 0xFF, by: 0x11) {
        for blue in stride(from: 0, through: 0xFF, by: 0x11) {
          let rgb = UInt32(red << 16 | green << 8 | blue)
          let result = ColorMath.legible(rgb, on: Hex.canvas, minimumContrast: 3)
          let ratio = ColorMath.contrastRatio(result, Hex.canvas)
          if ratio < 3 { failures.append("\(String(rgb, radix: 16)): \(ratio)") }
        }
      }
    }
    #expect(failures.isEmpty, "\(failures.count)개 실패, 처음 몇 개: \(failures.prefix(5))")
  }

  /// 링·체크 점에 실제로 쓰는 `categoryMarkRGB`가 놓이는 면(canvas, surface, selectedFill) 위에서 격자 전부 3:1을 넘는다.
  @Test(arguments: ThemeColorTests.markBackgrounds)
  func everyGridColorIsAtLeastThreeToOneAsCategoryMark(_ background: Background) {
    var failures: [String] = []
    for red in stride(from: 0, through: 0xFF, by: 0x11) {
      for green in stride(from: 0, through: 0xFF, by: 0x11) {
        for blue in stride(from: 0, through: 0xFF, by: 0x11) {
          let rgb = UInt32(red << 16 | green << 8 | blue)
          let hex = "#" + String(format: "%06X", rgb)
          guard let mark = DesignTokens.categoryMarkRGB(forHex: hex, on: background.value) else {
            failures.append("\(hex): nil")
            continue
          }
          let ratio = ColorMath.contrastRatio(mark, background.value)
          if ratio < 3 { failures.append("\(hex): \(ratio)") }
        }
      }
    }
    #expect(failures.isEmpty, "\(background.name): \(failures.count)개 실패, 처음 몇 개: \(failures.prefix(5))")
  }

  @Test func alreadyLegibleColorsStay() {
    #expect(ColorMath.legible(0xF2C94C, on: Hex.surface) == 0xF2C94C)
    #expect(ColorMath.legible(0xEB5757, on: Hex.surface) == 0xEB5757)
  }

  @Test func neutralColorsStayNeutral() {
    for rgb: UInt32 in [0x000000, 0x333333, 0x808080] {
      let result = ColorMath.legible(rgb, on: Hex.surface)
      let red = (result >> 16) & 0xFF
      let green = (result >> 8) & 0xFF
      let blue = result & 0xFF
      #expect(red == green && green == blue, "\(String(rgb, radix: 16)) -> \(String(result, radix: 16))")
    }
  }

  /// 파이썬 기준 구현의 값(`#000000` → `#898989`)과 한 단계 안에서 같다.
  @Test func blackBecomesMidGray() {
    let result = ColorMath.legible(0x000000, on: Hex.surface)
    #expect(abs(Int(result & 0xFF) - 0x89) <= 1)
  }

  @Test func darkBrandKeepsGreenHueAndGetsBrighter() {
    let result = ColorMath.legible(Hex.brand, on: Hex.surface)
    #expect(result != Hex.brand)
    let red = (result >> 16) & 0xFF
    let green = (result >> 8) & 0xFF
    let blue = result & 0xFF
    #expect(green > red && green > blue)
    // 파이썬 기준 구현의 값(`#62946E`)과 채널마다 한 단계 안에서 같다.
    #expect(abs(Int(red) - 0x62) <= 1)
    #expect(abs(Int(green) - 0x94) <= 1)
    #expect(abs(Int(blue) - 0x6E) <= 1)
  }

  @Test func lowerMinimumBrightensNoMoreThanHigherMinimum() {
    let samples: [UInt32] = [0x43654B, 0x1A2B3C, 0x000000, 0x5C2A2A]
    for rgb in samples {
      let relaxed = ColorMath.legible(rgb, on: Hex.canvas, minimumContrast: 3)
      let strict = ColorMath.legible(rgb, on: Hex.canvas, minimumContrast: 4.5)
      #expect(ColorMath.relativeLuminance(relaxed) <= ColorMath.relativeLuminance(strict))
    }
  }

  // MARK: 카테고리 색

  @Test func categoryTextColorFallsBackToMutedWhenMissingOrUnparsable() {
    #expect(DesignTokens.categoryTextColor(forHex: nil) == DesignTokens.Palette.textMuted)
    #expect(DesignTokens.categoryTextColor(forHex: "not-a-color") == DesignTokens.Palette.textMuted)
  }

  @Test func categoryMarkColorFallsBackToUncategorizedWhenMissingOrUnparsable() {
    #expect(DesignTokens.categoryMarkColor(forHex: nil) == DesignTokens.Palette.uncategorized)
    #expect(DesignTokens.categoryMarkColor(forHex: "#FFF") == DesignTokens.Palette.uncategorized)
  }

  /// 이미 읽히는 색은 그대로 두고, 어두운 색만 밝힌다.
  @Test func categoryTextColorOnlyBrightensDarkColors() {
    #expect(DesignTokens.categoryTextColor(forHex: "#F2C94C") == DesignTokens.Palette.highlight)
    #expect(DesignTokens.categoryTextColor(forHex: "#56CCF2") == Self.stored("#56CCF2"))
    #expect(DesignTokens.categoryTextColor(forHex: "#43654B") != Self.stored("#43654B"))
  }

  @Test func categoryMarkRGBIsNilWhenMissingOrUnparsable() {
    #expect(DesignTokens.categoryMarkRGB(forHex: nil) == nil)
    #expect(DesignTokens.categoryMarkRGB(forHex: "") == nil)
    #expect(DesignTokens.categoryMarkRGB(forHex: "#FFF") == nil)
    #expect(DesignTokens.categoryMarkRGB(forHex: "not-a-color") == nil)
    #expect(DesignTokens.categoryMarkRGB(forHex: "#GGGGGG") == nil)
  }

  /// 기본 면은 canvas다. 이미 3:1을 넘는 색은 그대로 남는다.
  @Test func categoryMarkRGBDefaultsToCanvasAndKeepsBrightColors() {
    #expect(DesignTokens.categoryMarkRGB(forHex: "#56CCF2") == 0x56CCF2)
    #expect(
      DesignTokens.categoryMarkRGB(forHex: "#43654B") == DesignTokens.categoryMarkRGB(forHex: "#43654B", on: Hex.canvas))
  }

  /// 더 밝은 면(selectedFill) 위에서는 같은 어두운 색을 canvas 때보다 같거나 더 밝게 보정한다.
  @Test func categoryMarkIsAtLeastAsBrightOnLighterBackground() throws {
    for hex in ["#43654B", "#1A2B3C", "#000000", "#5C2A2A"] {
      let onCanvas = try #require(DesignTokens.categoryMarkRGB(forHex: hex, on: Hex.canvas))
      let onSelected = try #require(DesignTokens.categoryMarkRGB(forHex: hex, on: Hex.selectedFill))
      #expect(ColorMath.relativeLuminance(onSelected) >= ColorMath.relativeLuminance(onCanvas), "\(hex)")
    }
  }

  @Test func categoryMarkColorBrightensDarkColorsOnly() {
    #expect(DesignTokens.categoryMarkColor(forHex: "#56CCF2") == Self.stored("#56CCF2"))
    #expect(DesignTokens.categoryMarkColor(forHex: "#1A2B3C") != Self.stored("#1A2B3C"))
  }

  /// 매일메일 카드의 색조: 바탕 위 글 강조와 기본·보조 글자가 읽힌다(4.5:1 이상).
  @Test func maeilTintsKeepTheirTextLegible() {
    for (fill, accent) in [
      (Hex.maeilBackendFill, Hex.maeilBackendAccent), (Hex.maeilFrontendFill, Hex.maeilFrontendAccent),
    ] {
      #expect(ColorMath.contrastRatio(accent, fill) >= 4.5)
      #expect(ColorMath.contrastRatio(Hex.textPrimary, fill) >= 4.5)
      #expect(ColorMath.contrastRatio(Hex.textSecondary, fill) >= 4.5)
    }
  }

  /// 저장된 `#RRGGBB`를 보정 없이 그린 색. 보정한 값이 이 값과 같은지(그대로 둠) 다른지(밝힘)를 견주는 기준이다.
  private static func stored(_ hex: String) -> Color {
    let rgb = DesignTokens.rgb(fromHex: hex) ?? 0
    return Color(
      .sRGB, red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255,
      blue: Double(rgb & 0xFF) / 255, opacity: 1)
  }
}
