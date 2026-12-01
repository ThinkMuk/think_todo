import SwiftUI

/// 카드 면의 높이 단계. surface는 바탕 위의 카드, raised는 카드 위(시트 안 카드, 입력창)에 올린 면이다.
enum SurfaceLevel {
  case surface, raised

  var color: Color {
    switch self {
    case .surface: DesignTokens.Palette.surface
    case .raised: DesignTokens.Palette.raised
    }
  }
}

/// 둥근 카드 면.
struct SurfaceCard<Content: View>: View {
  private let level: SurfaceLevel
  private let padding: CGFloat
  private let content: Content

  init(
    _ level: SurfaceLevel = .surface, padding: CGFloat = DesignTokens.Space.md,
    @ViewBuilder content: () -> Content
  ) {
    self.level = level
    self.padding = padding
    self.content = content()
  }

  var body: some View {
    content
      .padding(padding)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(level.color, in: RoundedRectangle(cornerRadius: DesignTokens.Radius.card))
  }
}

/// 목록 행 틀: 왼쪽(체크 등)·가운데·오른쪽. 최소 높이 Size.rowMin(터치 56, 맥 40).
/// 맥에서 선택되지 않은 행에 포인터가 올라오면 옅은 호버 면이 뜬다(선택 면과 같은 자리·모양).
/// 선택되면 selectedFill 면(모서리 Radius.control)을 깐다. 면은 행 내용보다 좌우로 8pt씩 넓고 위아래 구분선에서 2pt 떨어진다.
/// 면이 행 바깥으로 나오므로 부모의 안쪽 여백이 8pt 이상이어야 한다(카드 안 목록은 카드 여백 16).
struct ListRowFrame<Leading: View, Content: View, Trailing: View>: View {
  /// 선택 면이 행 내용 좌우로 더 나오는 길이.
  private static var faceBleed: CGFloat { DesignTokens.Space.xs }
  /// 선택 면이 행 위아래(구분선)에서 안쪽으로 물러나는 길이.
  private static var faceInset: CGFloat { 2 }

  private let isSelected: Bool
  private let leading: Leading
  private let content: Content
  private let trailing: Trailing
  private let forcedHover: Bool

  /// `forcedHover`는 갤러리가 호버 모양을 정지 그림으로 보일 때만 켠다.
  init(
    isSelected: Bool = false,
    forcedHover: Bool = false,
    @ViewBuilder leading: () -> Leading,
    @ViewBuilder content: () -> Content,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.isSelected = isSelected
    self.forcedHover = forcedHover
    self.leading = leading()
    self.content = content()
    self.trailing = trailing()
  }

  var body: some View {
    HStack(spacing: DesignTokens.Space.sm) {
      leading
      content
        .frame(maxWidth: .infinity, alignment: .leading)
      trailing
    }
    .padding(.vertical, DesignTokens.Density.current.rowInset)
    .frame(minHeight: DesignTokens.Size.rowMin)
    .background {
      if isSelected {
        RoundedRectangle(cornerRadius: DesignTokens.Radius.control)
          .fill(DesignTokens.Palette.selectedFill)
          .padding(.horizontal, -Self.faceBleed)
          .padding(.vertical, Self.faceInset)
      }
    }
    .hoverHighlight(
      isEnabled: !isSelected, forced: forcedHover, horizontal: -Self.faceBleed, vertical: Self.faceInset)
  }
}

extension ListRowFrame where Trailing == EmptyView {
  /// 오른쪽에 둘 것이 없는 행.
  init(
    isSelected: Bool = false,
    forcedHover: Bool = false,
    @ViewBuilder leading: () -> Leading,
    @ViewBuilder content: () -> Content
  ) {
    self.init(
      isSelected: isSelected, forcedHover: forcedHover, leading: leading, content: content, trailing: { EmptyView() })
  }
}

/// 구분선. line 색 1pt(화면 배율 기준 1픽셀이 아니라 1pt), 왼쪽 들여쓰기 선택.
struct Hairline: View {
  private let leadingInset: CGFloat

  init(leadingInset: CGFloat = 0) {
    self.leadingInset = leadingInset
  }

  var body: some View {
    Rectangle()
      .fill(DesignTokens.Palette.line)
      .frame(height: 1)
      .padding(.leading, leadingInset)
      .accessibilityHidden(true)
  }
}

/// 화면 위쪽의 큰 제목 머리("관리", "설정"). display 글꼴 textPrimary, 머리글로 읽힌다.
/// 좌우 md, 위 sm, 아래 xs 여백을 스스로 가진다(아래 내용의 여백 md와 합쳐 화면마다 같은 자리에 놓인다).
struct LargeTitleHeader: View {
  private let title: String

  init(_ title: String) {
    self.title = title
  }

  var body: some View {
    HStack {
      Text(title)
        .font(DesignTokens.Typography.display)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: 0)
    }
    .padding(.horizontal, DesignTokens.Space.md)
    .padding(.top, DesignTokens.Space.sm)
    .padding(.bottom, DesignTokens.Space.xs)
  }
}
