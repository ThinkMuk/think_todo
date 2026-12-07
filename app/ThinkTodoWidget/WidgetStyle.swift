import AppIntents
import SwiftUI
import WidgetKit

// MARK: - 위젯 편집에서 고르는 값

/// 위젯 편집(길게 눌러 나오는 화면)에서 고르는 모양. 순수 계산이 쓰는 `WidgetStyleKind`로 바뀐다(`kind`).
enum WidgetStyleOption: String, AppEnum {
  case standard
  case translucent

  static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "스타일")
  static let caseDisplayRepresentations: [WidgetStyleOption: DisplayRepresentation] = [
    .standard: DisplayRepresentation(title: "기본"),
    .translucent: DisplayRepresentation(title: "반투명"),
  ]

  var kind: WidgetStyleKind {
    switch self {
    case .standard: .standard
    case .translucent: .translucent
    }
  }
}

/// 위젯의 설정. 스타일 하나뿐이고 기본은 기본 스타일이다(설계 결정 ③).
struct TodayConfigurationIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "오늘 할 일"
  static let description = IntentDescription("위젯의 모양을 고릅니다.")

  @Parameter(title: "스타일", default: .standard) var style: WidgetStyleOption

  init() {}
}

// MARK: - 색과 면

extension Color {
  /// `DesignTokens.Palette.Hex`의 값에서 색을 만든다. `DesignTokens`의 `Color(hex:)`는 그 파일 안에서만 쓰이므로 위젯 쪽에 따로 둔다.
  init(widgetHex hex: UInt32, opacity: Double = 1) {
    self.init(
      .sRGB,
      red: Double((hex >> 16) & 0xFF) / 255,
      green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255,
      opacity: opacity)
  }
}

/// 위젯의 색·면 값. 설계 4.1(기본), 4.2(반투명), 4.3(시스템 모드)을 한곳에 모았다.
///
/// 시스템 모드(`widgetRenderingMode`가 `fullColor`가 아님)의 글자·링·체크 값은 두 스타일이 같다. 색이 사라지므로 모양·굵기·불투명도로만 구분한다.
/// 다른 것은 반투명 스타일이 초록 틴트를 더 까는지뿐이고, 그것만 `showsGlassTint`로 가른다.
struct WidgetTheme {
  enum Mode: Equatable {
    case standard
    case translucent
    case system
  }

  private typealias Hex = DesignTokens.Palette.Hex
  private typealias Palette = DesignTokens.Palette

  let mode: Mode

  /// 콘텐츠 뒤에 초록 틴트(`WidgetGlassTintLayer`)를 까는지. 반투명 스타일이면서 홈 화면 모양이 투명·색조(`.accented`)일 때만 참이다.
  /// 시스템이 유리로 받치는 이 모드에서만 배경화면이 비치고 틴트가 의미가 있다. 잠금화면(`.vibrant`)과 전체 색에서는 항상 거짓이다.
  let showsGlassTint: Bool

  init(style: WidgetStyleKind, renderingMode: WidgetRenderingMode) {
    if renderingMode == .fullColor {
      mode = style == .translucent ? .translucent : .standard
      showsGlassTint = false
    } else {
      mode = .system
      showsGlassTint = style == .translucent && renderingMode == .accented
    }
  }

  var isSystem: Bool { mode == .system }

  // MARK: 글자

  var textPrimary: Color {
    switch mode {
    case .standard: Palette.textPrimary
    case .translucent: .white.opacity(0.96)
    case .system: .white
    }
  }

  var textSecondary: Color {
    switch mode {
    case .standard: Palette.textSecondary
    case .translucent: .white.opacity(0.72)
    case .system: .white.opacity(0.7)
    }
  }

  /// 끝낸 줄, 작은 보조 글자. 반투명 스타일에는 셋째 글자 색이 없어(설계 4.2) 둘째 글자와 같다.
  var textMuted: Color {
    switch mode {
    case .standard: Palette.textMuted
    case .translucent: .white.opacity(0.72)
    case .system: .white.opacity(0.6)
    }
  }

  // MARK: 링과 날짜

  var ringTrack: Color {
    switch mode {
    case .standard: Palette.line
    case .translucent: .white.opacity(0.16)
    case .system: .white.opacity(0.25)
    }
  }

  /// 달력과 할 일 목록 사이 가름선. 링 트랙과 같은 값이다.
  var divider: Color { ringTrack }

  /// 오늘 날짜 숫자. 시스템 모드는 색이 없어 굵기와 밑줄로 가른다(`isSystem`).
  var today: Color {
    isSystem ? .white : Palette.highlight
  }

  /// 링을 다 채웠을 때 가운데 체크 색.
  var doneGlyph: Color {
    isSystem ? .white : Palette.done
  }

  /// 카테고리 색을 이 면 위에서 3:1로 읽히게 보정할 때 기준이 되는 면 색(링, 줄 끝의 점).
  /// 바탕 그라디언트의 밝은 쪽을 쓴다(밝은 쪽에서 읽히면 어두운 쪽에서도 읽힌다).
  var markBackground: UInt32 {
    switch mode {
    case .standard: 0x232924
    case .translucent: 0x3A4A40
    case .system: Hex.canvas
    }
  }

  // MARK: 고른 날

  /// 고른 날 칸 뒤의 면. 시스템 모드는 면 없이 선만 그린다.
  var selectedFill: Color? {
    switch mode {
    case .standard: Palette.selectedFill
    case .translucent: .white.opacity(0.16)
    case .system: nil
    }
  }

  var selectedStroke: Color? {
    switch mode {
    case .standard: nil
    case .translucent: .white.opacity(0.30)
    case .system: .white
    }
  }

  var selectedStrokeWidth: CGFloat {
    isSystem ? 1.5 : 1
  }

  // MARK: 목록 면

  /// 할 일 목록을 담는 면의 색. 시스템 모드는 면을 그리지 않는다.
  var listFill: Color? {
    switch mode {
    case .standard: Palette.raised.opacity(0.6)
    case .translucent: .white.opacity(0.09)
    case .system: nil
    }
  }

  var listStroke: Color? {
    mode == .translucent ? .white.opacity(0.12) : nil
  }

  // MARK: 체크 원과 추가 단추

  /// 끝낸 줄의 채운 원 색. 전체 색은 두 스타일 모두 초록 `brandBright`(설계 4.2, 4.3), 시스템 모드는 한 색이다.
  var checkFill: Color {
    isSystem ? .white : Palette.brandBright
  }

  /// 안 한 줄의 테두리 색. 카테고리 색은 원이 아니라 줄 끝의 점이 맡는다(`categoryDotColor`).
  var checkRing: Color {
    switch mode {
    case .standard: Palette.lineStrong
    case .translucent: .white.opacity(0.55)
    case .system: .white
    }
  }

  /// 줄 끝의 카테고리 점 색. 시스템 모드는 색이 빠져 뜻이 없으니 그리지 않고(설계 4.3), 카테고리가 없는 줄에도 점이 없다(`nil`).
  func categoryDotColor(forHex hex: String?) -> Color? {
    guard !isSystem, let hex else { return nil }
    return DesignTokens.categoryMarkColor(forHex: hex, on: markBackground)
  }

  /// 채운 원 안의 체크 색.
  var checkGlyph: Color {
    Palette.canvas
  }

  var addFill: Color {
    mode == .translucent ? Palette.brandBright : Palette.brand
  }

  var addGlyph: Color {
    switch mode {
    case .standard: Palette.onBrand
    case .translucent: Palette.canvas
    case .system: .white
    }
  }
}

/// 위젯 바탕(`containerBackground`). 시스템 모드에서는 시스템이 이 바탕을 걷어 내고 자기 것으로 바꾼다(설계 4.3).
/// 그 자리의 초록은 바탕으로는 못 남기고 콘텐츠 층의 이미지로만 남긴다(`WidgetGlassTintLayer`).
struct WidgetBackground: View {
  let mode: WidgetTheme.Mode

  var body: some View {
    switch mode {
    case .standard, .system:
      // 위에서 아래로 어두운 초록 회색, 위쪽 가장자리에 흰색 8% 안쪽 선(설계 4.1).
      ZStack {
        LinearGradient(
          colors: [Color(widgetHex: 0x232924), Color(widgetHex: 0x1A1E1B)], startPoint: .top, endPoint: .bottom)
        ContainerRelativeShape()
          .strokeBorder(
            LinearGradient(
              colors: [.white.opacity(0.08), .white.opacity(0)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.25)),
            lineWidth: 1)
      }
    case .translucent:
      // 밝은 초록 회색 대각 그라디언트, 왼쪽 위에서 번지는 흰색 10% 빛, 흰색 22% 안쪽 선(위쪽이 더 밝게). 설계 4.2.
      // 홈 화면 모양이 기본(밝게·어둡게)이면 시스템이 위젯을 불투명하게 받쳐 배경화면이 비치지 않으므로(플랫폼 제약) 이 불투명한 면으로 그린다.
      ZStack {
        LinearGradient(
          colors: [Color(widgetHex: 0x3A4A40), Color(widgetHex: 0x2B3830)], startPoint: .topLeading,
          endPoint: .bottomTrailing)
        RadialGradient(
          colors: [.white.opacity(0.10), .white.opacity(0)], center: .topLeading, startRadius: 0, endRadius: 280)
        ContainerRelativeShape()
          .strokeBorder(
            LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.14)], startPoint: .top, endPoint: .bottom),
            lineWidth: 1)
      }
    }
  }
}
