import SwiftUI

/// 카테고리 섹션 제목. 이름을 카테고리 색(읽히게 보정한 값)으로 굵게 쓰고 오른쪽에 `완료/전체`를 둔다. name이 nil이면 "미분류"(textMuted).
struct CategorySectionHeader: View {
  private let name: String?
  private let colorHex: String?
  private let done: Int
  private let total: Int
  private let background: UInt32

  /// `background`는 제목이 놓일 면의 색(canvas 또는 surface). 면마다 읽히는 색이 달라 기본값 없이 넘겨받는다.
  init(name: String?, colorHex: String?, done: Int, total: Int, background: UInt32) {
    self.name = name
    self.colorHex = colorHex
    self.done = done
    self.total = total
    self.background = background
  }

  private var displayName: String { name ?? "미분류" }

  /// 이름이 없으면(미분류) 저장된 색이 있어도 쓰지 않는다.
  private var effectiveHex: String? { name == nil ? nil : colorHex }

  private var isAllDone: Bool { total > 0 && done == total }

  var body: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      Circle()
        .fill(DesignTokens.categoryMarkColor(forHex: effectiveHex, on: background))
        .frame(width: 8, height: 8)
      Text(displayName)
        .font(DesignTokens.Typography.label)
        .foregroundStyle(DesignTokens.categoryTextColor(forHex: effectiveHex, on: background))
        .lineLimit(1)
      Spacer(minLength: DesignTokens.Space.xs)
      if total > 0 {
        Text("\(done)/\(total)")
          .font(DesignTokens.Typography.caption)
          .monospacedDigit()
          .foregroundStyle(isAllDone ? DesignTokens.Palette.done : DesignTokens.Palette.textSecondary)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(total > 0 ? "\(displayName), \(total)개 중 \(done)개 완료" : displayName)
    .accessibilityAddTraits(.isHeader)
  }
}
