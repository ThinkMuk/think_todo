import CoreGraphics
import SwiftUI
import WidgetKit

/// 반투명 스타일이 홈 화면 모양 투명·색조(`.accented`)에서 유리 위에 까는 초록 틴트의 값과 이미지.
///
/// 코드로 만든 작은 이미지다(에셋을 두지 않는다). 시스템이 `containerBackground`를 걷어 내고 모든 색을 흰색 단색으로 칠하는 모드에서
/// 색이 남는 길은 `widgetAccentedRenderingMode(.fullColor)`를 붙인 `Image`뿐이라(Color·Shape는 안 남는다) 면이 아니라 이미지로 만든다.
enum WidgetGlassTint {
  /// 틴트의 불투명도. 캔버스 승인값 36%.
  static let opacity: Double = 0.36

  /// 이미지 한 변의 픽셀 수. 대각 그라디언트라 작아도 늘려 그리면 부드럽다.
  private static let side = 64

  /// 왼쪽 위 색 `rgb(62,143,94)`와 오른쪽 아래 색 `rgb(39,98,63)`.
  private static let startRGB: (r: Double, g: Double, b: Double) = (62, 143, 94)
  private static let endRGB: (r: Double, g: Double, b: Double) = (39, 98, 63)

  /// 만들지 못하면 nil이고, 그때는 틴트 없이 시스템 모드 그대로 그린다.
  static let image: CGImage? = makeImage()

  private static func makeImage() -> CGImage? {
    let space = CGColorSpace(name: CGColorSpace.sRGB)
    guard
      let space,
      let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let gradient = CGGradient(
        colorsSpace: space,
        colors: [color(startRGB), color(endRGB)] as CFArray,
        locations: nil)
    else { return nil }
    // 비트맵의 원점은 왼쪽 아래다. 화면의 왼쪽 위(0, side)에서 오른쪽 아래(side, 0)로 그린다.
    context.drawLinearGradient(
      gradient,
      start: CGPoint(x: 0, y: side),
      end: CGPoint(x: side, y: 0),
      options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    return context.makeImage()
  }

  private static func color(_ rgb: (r: Double, g: Double, b: Double)) -> CGColor {
    CGColor(srgbRed: rgb.r / 255, green: rgb.g / 255, blue: rgb.b / 255, alpha: opacity)
  }
}

/// 홈 화면 세 크기의 콘텐츠 맨 뒤에 깔리는 초록 틴트 면. 안쪽 여백 바깥, 위젯 전체를 덮는다.
///
/// 모서리는 시스템이 위젯 모양대로 자르므로 따로 자르지 않는다.
/// `widgetAccentedRenderingMode`가 iOS 18 / macOS 15부터라 그 아래에서는 아무것도 그리지 않는다(시스템 모드 그대로).
struct WidgetGlassTintLayer: View {
  var body: some View {
    if #available(iOS 18.0, macOS 15.0, *) {
      if let cgImage = WidgetGlassTint.image {
        Image(decorative: cgImage, scale: 1)
          .resizable()
          .interpolation(.high)
          .widgetAccentedRenderingMode(.fullColor)
          .accessibilityHidden(true)
      }
    }
  }
}
