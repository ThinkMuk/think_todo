import SwiftUI

/// 색과 간격은 여기서만 정한다. 화면에 쓰는 값은 아래 `Palette`, `Space`, `Radius`, `Size`, `Typography`다.
enum DesignTokens {
  /// 바탕이 어두우므로 앱은 항상 다크 모드로 그린다(시스템 글자색이 바탕과 맞게).
  static let colorScheme = ColorScheme.dark

  /// 카테고리에 고를 수 있는 색. `hex`는 계약의 `#RRGGBB`(대문자)와 같은 글자라 그대로 저장한다.
  struct CategoryColor: Identifiable {
    let hex: String
    let name: String
    let color: Color
    var id: String { hex }
  }

  static let categoryPalette: [CategoryColor] = [
    CategoryColor(hex: "#F2C94C", name: "노랑", color: Color(hex: 0xF2C94C)),
    CategoryColor(hex: "#F2994A", name: "주황", color: Color(hex: 0xF2994A)),
    CategoryColor(hex: "#EB5757", name: "빨강", color: Color(hex: 0xEB5757)),
    CategoryColor(hex: "#BB6BD9", name: "보라", color: Color(hex: 0xBB6BD9)),
    CategoryColor(hex: "#56CCF2", name: "하늘", color: Color(hex: 0x56CCF2)),
    CategoryColor(hex: "#6FCF97", name: "초록", color: Color(hex: 0x6FCF97)),
  ]

  /// `#RRGGBB`(대소문자 무관)만 읽는다. `#` 없음·3자리·8자리·16진수 아닌 글자는 `nil`.
  /// `UInt32(_, radix:)`는 부호(`+`)를 받아 주므로 글자를 하나씩 직접 읽는다.
  static func rgb(fromHex hex: String) -> UInt32? {
    let bytes = Array(hex.utf8)
    guard bytes.count == 7, bytes[0] == UInt8(ascii: "#") else { return nil }
    var value: UInt32 = 0
    for byte in bytes.dropFirst() {
      let digit: UInt32
      switch byte {
      case UInt8(ascii: "0")...UInt8(ascii: "9"): digit = UInt32(byte - UInt8(ascii: "0"))
      case UInt8(ascii: "a")...UInt8(ascii: "f"): digit = UInt32(byte - UInt8(ascii: "a")) + 10
      case UInt8(ascii: "A")...UInt8(ascii: "F"): digit = UInt32(byte - UInt8(ascii: "A")) + 10
      default: return nil
      }
      value = (value << 4) | digit
    }
    return value
  }

}

extension Color {
  fileprivate init(hex: UInt32) {
    self.init(
      .sRGB,
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255,
      opacity: 1)
  }
}

// MARK: - 테마 토큰
// 위젯 타깃도 이 파일을 함께 컴파일한다. 아래에는 SwiftUI·Foundation만 쓰고 `Components/`나 코어 타입을 참조하지 않는다.

extension DesignTokens {
  /// 앱 테마의 색. `Hex`는 대비 계산에 쓰는 값이고, 같은 이름의 `Color`가 화면에 그리는 값이다.
  enum Palette {
    enum Hex {
      /// 화면 바탕.
      static let canvas: UInt32 = 0x161816
      /// 카드·구역 면.
      static let surface: UInt32 = 0x1F2320
      /// 올라온 면(입력창, 시트 안 카드).
      static let raised: UInt32 = 0x2A2F2B
      /// 구분선(장식).
      static let line: UInt32 = 0x363C37
      /// 입력 밑줄, 미완료 체크 원(3:1 이상 필요한 선).
      static let lineStrong: UInt32 = 0x76827A
      /// 기본 글자.
      static let textPrimary: UInt32 = 0xF2F4F1
      /// 보조 글자.
      static let textSecondary: UInt32 = 0xA8B0AA
      /// 흐린 글자(자리 표시, 미분류). canvas·surface·raised 위에서만 쓴다.
      static let textMuted: UInt32 = 0x909992
      /// 대표색. 꽉 찬 버튼 배경.
      static let brand: UInt32 = 0x43654B
      /// 주 버튼 눌림.
      static let brandPressed: UInt32 = 0x38553F
      /// 대표색 면 위 글자.
      static let onBrand: UInt32 = 0xF4F8F3
      /// 다크 바탕 위 글자·아이콘·선용 밝은 변형. 탭/사이드바 강조(`navTint`).
      static let brandBright: UInt32 = 0x8FCB9C
      /// 보조 버튼 면.
      static let brandSoft: UInt32 = 0x243127
      /// 보조 버튼 눌림.
      static let brandSoftPressed: UInt32 = 0x2A3B2E
      /// 선택된 행·날짜 면.
      static let selectedFill: UInt32 = 0x2A372D
      /// 보조 노랑: 오늘 표시, 배지.
      static let highlight: UInt32 = 0xF2C94C
      /// 노랑 면 위 글자.
      static let onHighlight: UInt32 = 0x161816
      /// 완료(`brandBright`와 같은 값).
      static let done: UInt32 = 0x8FCB9C
      /// 미분류(또는 삭제된·아직 모르는 카테고리) 색.
      static let uncategorized: UInt32 = 0x8E8E93
      /// 경고·삭제 글자/아이콘.
      static let danger: UInt32 = 0xFF6F66
      /// 삭제 버튼 면.
      static let dangerSoft: UInt32 = 0x452624
      /// 삭제 버튼 눌림.
      static let dangerSoftPressed: UInt32 = 0x55302D
      /// 매일메일 카드 색조: 백엔드 푸른빛 바탕과 그 위 글 강조.
      static let maeilBackendFill: UInt32 = 0x1D2430
      static let maeilBackendAccent: UInt32 = 0x9DBDF0
      static let maeilBackendLine: UInt32 = 0x2E3B4F
      /// 매일메일 카드 색조: 프론트엔드 코랄빛 바탕과 그 위 글 강조.
      static let maeilFrontendFill: UInt32 = 0x2A211F
      static let maeilFrontendAccent: UInt32 = 0xF2A88E
      static let maeilFrontendLine: UInt32 = 0x4A3530
    }

    /// 화면 바탕.
    static let canvas = Color(hex: Hex.canvas)
    /// 카드·구역 면.
    static let surface = Color(hex: Hex.surface)
    /// 올라온 면(입력창, 시트 안 카드).
    static let raised = Color(hex: Hex.raised)
    /// 구분선(장식).
    static let line = Color(hex: Hex.line)
    /// 입력 밑줄, 미완료 체크 원(3:1 이상 필요한 선).
    static let lineStrong = Color(hex: Hex.lineStrong)
    /// 기본 글자.
    static let textPrimary = Color(hex: Hex.textPrimary)
    /// 보조 글자.
    static let textSecondary = Color(hex: Hex.textSecondary)
    /// 흐린 글자(자리 표시, 미분류). canvas·surface·raised 위에서만 쓴다.
    static let textMuted = Color(hex: Hex.textMuted)
    /// 대표색. 꽉 찬 버튼 배경. 다크 바탕에서 2.7:1이라 글자·아이콘·선에는 쓰지 않는다.
    static let brand = Color(hex: Hex.brand)
    /// 주 버튼 눌림.
    static let brandPressed = Color(hex: Hex.brandPressed)
    /// 대표색 면 위 글자.
    static let onBrand = Color(hex: Hex.onBrand)
    /// 다크 바탕 위 글자·아이콘·선용 밝은 변형.
    static let brandBright = Color(hex: Hex.brandBright)
    /// 보조 버튼 면.
    static let brandSoft = Color(hex: Hex.brandSoft)
    /// 보조 버튼 눌림.
    static let brandSoftPressed = Color(hex: Hex.brandSoftPressed)
    /// 선택된 행·날짜 면.
    static let selectedFill = Color(hex: Hex.selectedFill)
    /// 보조 노랑: 오늘 표시, 배지.
    static let highlight = Color(hex: Hex.highlight)
    /// 노랑 면 위 글자.
    static let onHighlight = Color(hex: Hex.onHighlight)
    /// 완료(`brandBright`와 같은 값).
    static let done = Color(hex: Hex.done)
    /// 미분류(또는 삭제된·아직 모르는 카테고리) 색 `#8E8E93`.
    static let uncategorized = Color(hex: Hex.uncategorized)
    /// 경고·삭제 글자/아이콘.
    static let danger = Color(hex: Hex.danger)
    /// 삭제 버튼 면.
    static let dangerSoft = Color(hex: Hex.dangerSoft)
    /// 삭제 버튼 눌림.
    static let dangerSoftPressed = Color(hex: Hex.dangerSoftPressed)
    /// 탭 바·사이드바 강조색. 앱 루트에 `.tint(DesignTokens.Palette.navTint)`로 건다.
    static let navTint = brandBright
    /// 매일메일 카드 색조(바탕, 글 강조, 테두리). 노랑은 "오늘" 표시색, 초록은 브랜드색과 겹쳐 쓰지 않는다.
    static let maeilBackendFill = Color(hex: Hex.maeilBackendFill)
    static let maeilBackendAccent = Color(hex: Hex.maeilBackendAccent)
    static let maeilBackendLine = Color(hex: Hex.maeilBackendLine)
    static let maeilFrontendFill = Color(hex: Hex.maeilFrontendFill)
    static let maeilFrontendAccent = Color(hex: Hex.maeilFrontendAccent)
    static let maeilFrontendLine = Color(hex: Hex.maeilFrontendLine)
  }

  /// 대비 계산. RGB는 `0xRRGGBB` 꼴의 `UInt32`다.
  enum ColorMath {
    /// WCAG 2.x 상대 휘도(0...1).
    static func relativeLuminance(_ rgb: UInt32) -> Double {
      func linear(_ shift: UInt32) -> Double {
        let channel = Double((rgb >> shift) & 0xFF) / 255
        return channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * linear(16) + 0.7152 * linear(8) + 0.0722 * linear(0)
    }

    /// WCAG 2.x 대비(1...21). 두 색의 순서는 상관없다.
    static func contrastRatio(_ a: UInt32, _ b: UInt32) -> Double {
      let first = relativeLuminance(a)
      let second = relativeLuminance(b)
      return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    /// `background` 위에서 `minimumContrast` 이상이면 그대로, 모자라면 색상·채도는 두고 HSL 밝기만 올린(이분 탐색) 값.
    /// 후보는 반올림한 RGB로 재므로, 어두운 바탕이면 결과는 항상 기준 이상이다(밝기 1.0은 흰색이라 어두운 바탕에서 반드시 통과한다).
    /// 밝기를 올리기만 하므로 어두운 바탕이 전제다. 밝은 바탕에서는 기준에 못 미칠 수 있다.
    static func legible(_ rgb: UInt32, on background: UInt32, minimumContrast: Double = 4.5) -> UInt32 {
      guard contrastRatio(rgb, background) < minimumContrast else { return rgb }
      let (hue, lightness, saturation) = toHLS(rgb)
      var low = lightness
      var high = 1.0
      for _ in 0..<20 {
        let middle = (low + high) / 2
        if contrastRatio(fromHLS(hue, middle, saturation), background) >= minimumContrast {
          high = middle
        } else {
          low = middle
        }
      }
      return fromHLS(hue, high, saturation)
    }

    /// RGB를 (색상, 밝기, 채도)로. 모두 0...1이다.
    private static func toHLS(_ rgb: UInt32) -> (Double, Double, Double) {
      let red = Double((rgb >> 16) & 0xFF) / 255
      let green = Double((rgb >> 8) & 0xFF) / 255
      let blue = Double(rgb & 0xFF) / 255
      let maxValue = max(red, green, blue)
      let minValue = min(red, green, blue)
      let lightness = (minValue + maxValue) / 2
      if minValue == maxValue { return (0, lightness, 0) }
      let spread = maxValue - minValue
      let saturation =
        lightness <= 0.5 ? spread / (maxValue + minValue) : spread / (2 - maxValue - minValue)
      let redDistance = (maxValue - red) / spread
      let greenDistance = (maxValue - green) / spread
      let blueDistance = (maxValue - blue) / spread
      let sector: Double
      if red == maxValue {
        sector = blueDistance - greenDistance
      } else if green == maxValue {
        sector = 2 + redDistance - blueDistance
      } else {
        sector = 4 + greenDistance - redDistance
      }
      let hue = (sector / 6).truncatingRemainder(dividingBy: 1)
      return (hue < 0 ? hue + 1 : hue, lightness, saturation)
    }

    /// (색상, 밝기, 채도)를 반올림한 RGB로.
    private static func fromHLS(_ hue: Double, _ lightness: Double, _ saturation: Double) -> UInt32 {
      func channel(_ value: Double) -> UInt32 { UInt32((value * 255).rounded()) }
      if saturation == 0 {
        let gray = channel(lightness)
        return (gray << 16) | (gray << 8) | gray
      }
      let upper =
        lightness <= 0.5 ? lightness * (1 + saturation) : lightness + saturation - lightness * saturation
      let lower = 2 * lightness - upper
      func component(_ rawHue: Double) -> Double {
        var shifted = rawHue.truncatingRemainder(dividingBy: 1)
        if shifted < 0 { shifted += 1 }
        if shifted < 1.0 / 6 { return lower + (upper - lower) * shifted * 6 }
        if shifted < 0.5 { return upper }
        if shifted < 2.0 / 3 { return lower + (upper - lower) * (2.0 / 3 - shifted) * 6 }
        return lower
      }
      let red = channel(component(hue + 1.0 / 3))
      let green = channel(component(hue))
      let blue = channel(component(hue - 1.0 / 3))
      return (red << 16) | (green << 8) | blue
    }
  }

  /// 섹션 제목처럼 글자로 쓸 카테고리 색. 저장된 색이 `background` 위에서 4.5:1이 안 되면 밝기만 올린다.
  /// `nil`이거나 못 읽는 값은 `Palette.textMuted`. 제목은 canvas나 surface 위에만 놓는다(surface가 더 불리해 기본값이다).
  static func categoryTextColor(forHex hex: String?, on background: UInt32 = Palette.Hex.surface) -> Color {
    guard let hex, let rgb = rgb(fromHex: hex) else { return Palette.textMuted }
    return Color(hex: ColorMath.legible(rgb, on: background))
  }

  /// 링·체크 원처럼 글자가 아닌 표시에 쓸 카테고리 색의 RGB. `background` 위에서 3:1이 안 되면 밝기만 올린다.
  /// `nil`이거나 못 읽는 값은 `nil`(쓰는 쪽이 `Palette.uncategorized`로 대신한다). `background`는 어두운 면(canvas·surface·selectedFill 등)이어야 한다.
  static func categoryMarkRGB(forHex hex: String?, on background: UInt32 = Palette.Hex.canvas) -> UInt32? {
    guard let hex, let rgb = rgb(fromHex: hex) else { return nil }
    return ColorMath.legible(rgb, on: background, minimumContrast: 3)
  }

  /// 링·체크 원처럼 글자가 아닌 표시에 쓸 카테고리 색(`background` 위에서 3:1 기준, 기본은 canvas).
  /// `nil`이거나 못 읽는 값은 `Palette.uncategorized`. 점이 놓이는 면을 `background`로 넘긴다.
  static func categoryMarkColor(forHex hex: String?, on background: UInt32 = Palette.Hex.canvas) -> Color {
    guard let rgb = categoryMarkRGB(forHex: hex, on: background) else { return Palette.uncategorized }
    return Color(hex: rgb)
  }

  /// 간격.
  enum Space {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let sm: CGFloat = 12
    static let md: CGFloat = 16
    static let lg: CGFloat = 20
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
  }

  /// 모서리 둥글기.
  enum Radius {
    static let chip: CGFloat = 8
    static let control: CGFloat = 14
    static let card: CGFloat = 20
    static let sheet: CGFloat = 28
  }

  /// 컨트롤 크기 한 벌. 손가락(터치)용과 포인터(맥)용 두 벌이 이름 붙은 값으로 있고, `current`가 플랫폼에 맞는 쪽을 고른다.
  /// 뷰는 값마다 `#if`를 쓰지 않고 `Size`(= `Density.current`)만 읽는다. 갤러리는 `Density.pointer`를 직접 넘겨 맥 밀도를 어느 플랫폼에서도 그린다.
  struct Density: Equatable, Sendable {
    var controlLarge: CGFloat
    var controlMedium: CGFloat
    var controlCompact: CGFloat
    /// 입력 캡슐(할 일 추가·빠른 메모)의 높이.
    var inputBar: CGFloat
    /// 눌러야 하는 것의 최소 클릭·터치 영역.
    var hitTarget: CGFloat
    var rowMin: CGFloat
    /// 체크 원의 지름.
    var check: CGFloat
    /// 아이콘 버튼의 심벌 글자 크기(`controlCompact` 원 안에 들어가야 해서 글자 크기 설정을 따르지 않는 고정 크기).
    var iconGlyph: CGFloat
    /// 목록 행 위아래 안쪽 여백. 행 높이는 `hitTarget + 2 * rowInset`이 되고 `rowMin`보다 작아지지 않는다.
    var rowInset: CGFloat

    /// 손가락용(iOS). 값을 바꾸면 iOS 화면이 달라진다.
    static let touch = Density(
      controlLarge: 54, controlMedium: 44, controlCompact: 36, inputBar: 48, hitTarget: 44, rowMin: 56, check: 26,
      iconGlyph: 16, rowInset: 8)

    // 맥은 포인터라 44pt 터치 기준 대신 32pt를 최소 클릭 영역으로 쓴다.
    /// 포인터용(맥).
    static let pointer = Density(
      controlLarge: 38, controlMedium: 32, controlCompact: 28, inputBar: 44, hitTarget: 32, rowMin: 44, check: 22,
      iconGlyph: 14, rowInset: 6)

    /// 이 플랫폼이 쓰는 밀도.
    static var current: Density {
      #if os(macOS)
        .pointer
      #else
        .touch
      #endif
    }

    // MARK: 값에서 이어지는 치수. 터치에서는 예전에 적어 두던 숫자와 같다(2, 14, 2pt, 28, 13).

    /// 입력 캡슐 안 오른쪽 버튼 영역이 캡슐 가장자리에서 떨어진 길이(터치 2, 맥 6).
    var quickAddTrailingInset: CGFloat { (inputBar - hitTarget) / 2 }
    /// 섹션 머리글 + 버튼의 보이는 아이콘이 클릭 영역 오른쪽 끝에서 떨어진 길이(터치 14).
    var iconTrailingBleed: CGFloat { (hitTarget - iconGlyph) / 2 }
    /// 체크 원 테두리 굵기(지름 26에서 2).
    var checkStroke: CGFloat { check / 13 }
    /// 카테고리 색 견본의 지름: 고름 링(`controlCompact`) 안쪽 4pt씩 들여 둔다(터치 28).
    var swatch: CGFloat { controlCompact - 8 }
    /// 견본 안 체크 심벌의 글자 크기(터치 13).
    var swatchGlyph: CGFloat { iconGlyph - 3 }
  }

  /// 컨트롤 높이와 터치·클릭 영역. 값은 `Density.current`가 정한다.
  enum Size {
    static var controlLarge: CGFloat { Density.current.controlLarge }
    static var controlMedium: CGFloat { Density.current.controlMedium }
    static var controlCompact: CGFloat { Density.current.controlCompact }
    /// 입력 캡슐(할 일 추가·빠른 메모)의 높이.
    static var inputBar: CGFloat { Density.current.inputBar }
    /// 눌러야 하는 것의 최소 클릭·터치 영역.
    static var hitTarget: CGFloat { Density.current.hitTarget }
    static var rowMin: CGFloat { Density.current.rowMin }
    /// 체크 원의 지름.
    static var check: CGFloat { Density.current.check }
    /// 아이콘 버튼의 심벌 글자 크기.
    static var iconGlyph: CGFloat { Density.current.iconGlyph }
  }

  /// 글자. iOS는 전부 시스템 텍스트 스타일이라 Dynamic Type을 따른다.
  /// 맥은 시스템이 글자를 작게 그려서 크기를 박는다(28 > 24 > 20 > 16 > 15 > 14 > 13 > 12 > 11). 굵기와 design은 iOS와 같다.
  enum Typography {
    #if os(macOS)
      static let display = Font.system(size: 28, weight: .bold)
      static let title = Font.system(size: 20, weight: .bold)
      static let heading = Font.system(size: 15, weight: .bold)
      /// 화면 맨 위의 한 줄 요약. 본문보다 한 단계 크다.
      static let lead = Font.system(size: 16)
      static let leadStrong = Font.system(size: 16, weight: .bold)
      static let body = Font.system(size: 14)
      static let bodyStrong = Font.system(size: 14, weight: .semibold)
      /// 섹션 제목, 버튼(중·소).
      static let label = Font.system(size: 13, weight: .semibold)
      static let caption = Font.system(size: 12)
      static let micro = Font.system(size: 11, weight: .semibold)
      /// 큰 숫자. 쓰는 곳에서 `.monospacedDigit()`을 건다.
      static let number = Font.system(size: 24, weight: .bold, design: .rounded)
    #else
      static let display = Font.system(.largeTitle, weight: .bold)
      static let title = Font.system(.title2, weight: .bold)
      static let heading = Font.system(.headline, weight: .bold)
      /// 화면 맨 위의 한 줄 요약. 본문보다 한 단계 크다.
      static let lead = Font.system(.title3)
      static let leadStrong = Font.system(.title3, weight: .bold)
      static let body = Font.system(.body)
      static let bodyStrong = Font.system(.body, weight: .semibold)
      /// 섹션 제목, 버튼(중·소).
      static let label = Font.system(.subheadline, weight: .semibold)
      static let caption = Font.system(.footnote)
      static let micro = Font.system(.caption2, weight: .semibold)
      /// 큰 숫자. 쓰는 곳에서 `.monospacedDigit()`을 건다.
      static let number = Font.system(.title, design: .rounded, weight: .bold)
    #endif

    /// 토큰을 거치지 않는 자리의 글자. 맥은 `size`로 박고, iOS는 시스템 텍스트 스타일 그대로다(굵기와 design도 그대로 넘긴다).
    static func fixedOnMac(
      _ style: Font.TextStyle, size: CGFloat, weight: Font.Weight? = nil, design: Font.Design? = nil
    ) -> Font {
      #if os(macOS)
        Font.system(size: size, weight: weight, design: design)
      #else
        Font.system(style, design: design, weight: weight)
      #endif
    }
  }
}
