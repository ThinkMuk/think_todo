import SwiftUI

/// 색과 간격은 여기서만 정한다(1단계는 시스템 기본 컴포넌트 위에 이 값만 얹는다).
enum DesignTokens {
  /// 바탕 `#191919`.
  static let background = Color(hex: 0x191919)
  /// 포인트 노랑 `#F2C94C`.
  static let accent = Color(hex: 0xF2C94C)
  /// 완료 초록 `#6FCF97`.
  static let done = Color(hex: 0x6FCF97)

  /// 바탕이 어두우므로 앱은 항상 다크 모드로 그린다(시스템 글자색이 바탕과 맞게).
  static let colorScheme = ColorScheme.dark

  enum Spacing {
    static let small: CGFloat = 8
    static let medium: CGFloat = 16
    static let large: CGFloat = 24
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
