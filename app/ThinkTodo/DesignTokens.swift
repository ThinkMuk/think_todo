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

  /// 미분류(또는 삭제된·아직 모르는 카테고리) 색 `#8E8E93`.
  static let uncategorized = Color(hex: 0x8E8E93)
  /// 달력 진행 링의 빈 바탕. 흰색 12%.
  static let ringTrack = Color.white.opacity(0.12)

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

  /// 저장된 색 글자에 맞는 표시 색. `#RRGGBB`로 읽히면 팔레트에 없어도(다른 기기에서 온 값) 그 색 그대로,
  /// `nil`이거나 읽히지 않으면 `uncategorized`.
  static func categoryColor(forHex hex: String?) -> Color {
    guard let hex, let rgb = rgb(fromHex: hex) else { return uncategorized }
    return Color(hex: rgb)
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
