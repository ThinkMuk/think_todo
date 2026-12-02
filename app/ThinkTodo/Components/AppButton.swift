import SwiftUI

/// 앱 버튼 모양. 종류(주·보조·글자만·삭제)와 크기(터치 54/44/36, 맥 38/32/28)를 고른다. `.buttonStyle(.app(.secondary, size: .medium))`처럼 쓴다.
/// 폭은 글자 폭이 기본이고 `fullWidth`면 가로로 꽉 찬다. 크기 값은 `density`(기본 `Density.current`)에서 온다.
struct AppButtonStyle: ButtonStyle {
  enum Kind { case primary, secondary, plain, destructive }
  /// 높이 큰/중간/작은. 터치 54 / 44 / 36, 맥 38 / 32 / 28.
  enum Size {
    case large, medium, compact

    func height(in density: DesignTokens.Density = .current) -> CGFloat {
      switch self {
      case .large: density.controlLarge
      case .medium: density.controlMedium
      case .compact: density.controlCompact
      }
    }

    var horizontalPadding: CGFloat {
      switch self {
      case .large: DesignTokens.Space.lg
      case .medium: DesignTokens.Space.md
      case .compact: DesignTokens.Space.sm
      }
    }

    var font: Font {
      switch self {
      case .large: DesignTokens.Typography.bodyStrong
      case .medium, .compact: DesignTokens.Typography.label
      }
    }
  }

  let kind: Kind
  let size: Size
  let fullWidth: Bool
  let density: DesignTokens.Density

  init(
    _ kind: Kind = .primary, size: Size = .large, fullWidth: Bool = false, density: DesignTokens.Density = .current
  ) {
    self.kind = kind
    self.size = size
    self.fullWidth = fullWidth
    self.density = density
  }

  func makeBody(configuration: Configuration) -> some View {
    AppButtonBody(configuration: configuration, kind: kind, size: size, fullWidth: fullWidth, density: density)
  }

  /// 종류·눌림·활성 상태로 정해지는 글자색, 바탕색, 투명도. 실제 버튼과 갤러리의 눌림 견본이 같은 값을 쓴다.
  struct Appearance: Equatable {
    let foreground: Color
    let background: Color
    let opacity: Double
  }

  /// 글자만 있는 버튼은 눌림을 투명도로 보인다. 비활성은 투명도를 낮추지 않고(낮추면 글자 대비가 2.4:1까지 떨어진다)
  /// 글자를 textMuted로 바꾼다. 주 버튼의 꽉 찬 면은 raised로 낮추고, 나머지는 자기 면(brandSoft·dangerSoft·투명)을 그대로 둔다.
  /// textMuted는 이 면들 위에서 모두 4.5:1 이상이다. 비활성은 눌려도 바뀌지 않는다.
  nonisolated static func appearance(kind: Kind, isPressed: Bool, isEnabled: Bool) -> Appearance {
    let palette = DesignTokens.Palette.self
    let pressed = isPressed && isEnabled
    let foreground: Color
    if !isEnabled {
      foreground = palette.textMuted
    } else {
      switch kind {
      case .primary: foreground = palette.onBrand
      case .secondary, .plain: foreground = palette.brandBright
      case .destructive: foreground = palette.danger
      }
    }
    let background: Color
    switch kind {
    case .primary:
      background = isEnabled ? (pressed ? palette.brandPressed : palette.brand) : palette.raised
    case .secondary: background = pressed ? palette.brandSoftPressed : palette.brandSoft
    case .plain: background = .clear
    case .destructive: background = pressed ? palette.dangerSoftPressed : palette.dangerSoft
    }
    let opacity = kind == .plain && pressed ? 0.6 : 1
    return Appearance(foreground: foreground, background: background, opacity: opacity)
  }
}

extension ButtonStyle where Self == AppButtonStyle {
  static func app(
    _ kind: AppButtonStyle.Kind = .primary, size: AppButtonStyle.Size = .large, fullWidth: Bool = false,
    density: DesignTokens.Density = .current
  ) -> AppButtonStyle {
    AppButtonStyle(kind, size: size, fullWidth: fullWidth, density: density)
  }
}

/// `ButtonStyle` 안에서는 `isEnabled` 환경값을 읽을 수 없어 뷰로 한 겹 감싼다.
private struct AppButtonBody: View {
  let configuration: ButtonStyleConfiguration
  let kind: AppButtonStyle.Kind
  let size: AppButtonStyle.Size
  let fullWidth: Bool
  let density: DesignTokens.Density

  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var isPressed: Bool { configuration.isPressed }

  var body: some View {
    let appearance = AppButtonStyle.appearance(kind: kind, isPressed: isPressed, isEnabled: isEnabled)
    label
      .font(size.font)
      .foregroundStyle(appearance.foreground)
      .multilineTextAlignment(.center)
      .padding(.horizontal, size.horizontalPadding)
      .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: size.height(in: density))
      .background(appearance.background, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.control))
      .opacity(appearance.opacity)
      // 낮은 칸(터치 36)도 터치 높이는 44를 확보한다(맥은 28 칸에 클릭 영역 32).
      .contentShape(HitShape(minimumHeight: density.hitTarget))
      .scaleEffect(kind == .primary && isPressed && !reduceMotion ? 0.98 : 1)
      .animation(.easeOut(duration: 0.12), value: isPressed)
  }

  /// 버튼 글자는 줄바꿈하지 않는다. 고정 폭이면 글자 폭만큼 늘리고, 꽉 찬 폭이면 모자랄 때 0.85배까지 줄인다.
  @ViewBuilder private var label: some View {
    if fullWidth {
      configuration.label
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    } else {
      configuration.label
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
    }
  }
}

/// 보이는 높이가 `minimumHeight`보다 낮으면 위아래로 넓혀 잡는 터치 영역.
private struct HitShape: Shape {
  let minimumHeight: CGFloat

  func path(in rect: CGRect) -> Path {
    let extra = max(0, (minimumHeight - rect.height) / 2)
    return Path(rect.insetBy(dx: 0, dy: -extra))
  }
}

/// 내비게이션 막대 글자 버튼의 무게. 주된 동작(저장·옮기기·완료)은 `primary`, 취소·편집 같은 나머지는 `regular`.
enum ToolbarTextRole {
  case primary, regular
}

extension View {
  /// 툴바의 글자 버튼에 붙인다. iOS는 시스템이 막대 항목마다 유리 캡슐을 그리므로 바탕 없이 글자색만 입힌다
  /// (앱 버튼 바탕을 얹으면 캡슐 안에 알약이 또 들어가 두 겹이 된다). 비활성 흐림은 시스템에 맡긴다.
  /// 맥에는 캡슐이 없어 앱 버튼 모양을 그대로 쓴다.
  @ViewBuilder
  func toolbarTextButton(_ role: ToolbarTextRole) -> some View {
    #if os(iOS)
      switch role {
      case .primary: foregroundStyle(DesignTokens.Palette.brandBright).fontWeight(.semibold)
      case .regular: foregroundStyle(DesignTokens.Palette.textPrimary)
      }
    #else
      buttonStyle(.app(role == .primary ? .secondary : .plain, size: .compact))
    #endif
  }
}

/// 아이콘만 있는 버튼. 보이는 원은 터치 36(맥 28), 클릭·터치 영역은 터치 44(맥 32).
/// 맥에서는 포인터가 올라오면 중립은 옅은 원 면이 뜨고, 브랜드·삭제는 원 색이 눌림 색으로 한 단계 짙어진다.
struct IconButton: View {
  enum Tone { case neutral, brand, danger }

  private let systemName: String
  private let accessibilityLabel: String
  private let tone: Tone
  private let forcedHover: Bool
  private let perform: () -> Void

  @Environment(\.isEnabled) private var isEnabled
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isHovering = false

  /// `forcedHover`는 갤러리가 호버 모양을 정지 그림으로 보일 때만 켠다.
  init(_ action: AppAction, tone: Tone = .neutral, forcedHover: Bool = false, perform: @escaping () -> Void) {
    self.init(
      systemName: action.symbolName, accessibilityLabel: action.accessibilityLabel, tone: tone,
      forcedHover: forcedHover, perform: perform)
  }

  init(
    systemName: String, accessibilityLabel: String, tone: Tone = .neutral, forcedHover: Bool = false,
    perform: @escaping () -> Void
  ) {
    self.systemName = systemName
    self.accessibilityLabel = accessibilityLabel
    self.tone = tone
    self.forcedHover = forcedHover
    self.perform = perform
  }

  private var isHighlighted: Bool { isEnabled && (isHovering || forcedHover) }

  var body: some View {
    Button(action: perform) {
      Image(systemName: systemName)
        // 원 안에 들어가야 하므로 글자 크기 설정을 따르지 않는 고정 크기다.
        .font(.system(size: DesignTokens.Size.iconGlyph, weight: .semibold))
        .foregroundStyle(foreground)
        .frame(width: DesignTokens.Size.controlCompact, height: DesignTokens.Size.controlCompact)
        .background(fill, in: Circle())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHighlighted)
        .frame(minWidth: DesignTokens.Size.hitTarget, minHeight: DesignTokens.Size.hitTarget)
        .contentShape(Rectangle())
    }
    .buttonStyle(IconPressStyle())
    .pointerHovering($isHovering)
    .opacity(isEnabled ? 1 : 0.4)
    .accessibilityLabel(accessibilityLabel)
    .help(accessibilityLabel)
  }

  private var foreground: Color {
    switch tone {
    case .neutral: DesignTokens.Palette.textSecondary
    case .brand: DesignTokens.Palette.brandBright
    case .danger: DesignTokens.Palette.danger
    }
  }

  /// 중립은 원 없이 아이콘만 둔다(호버 때만 옅은 원). 호버 면은 `line`이다: 호버된 행의 `raised` 면 위에서도 보여야 해서 `raised`보다 한 단계 밝다.
  private var fill: Color {
    switch tone {
    case .neutral: isHighlighted ? DesignTokens.Palette.line : .clear
    case .brand: isHighlighted ? DesignTokens.Palette.brandSoftPressed : DesignTokens.Palette.brandSoft
    case .danger: isHighlighted ? DesignTokens.Palette.dangerSoftPressed : DesignTokens.Palette.dangerSoft
    }
  }
}

/// 아이콘 버튼의 눌림: 투명도만 낮춘다.
private struct IconPressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.6 : 1)
      .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
  }
}
