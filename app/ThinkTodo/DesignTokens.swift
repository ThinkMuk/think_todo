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

  /// 저장된 색 글자에 맞는 표시 색. 목록에 없는 색(다른 기기에서 온 값)은 중간 회색으로 보인다.
  static func categoryColor(forHex hex: String) -> Color {
    categoryPalette.first { $0.hex == hex }?.color ?? Color.secondary
  }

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
