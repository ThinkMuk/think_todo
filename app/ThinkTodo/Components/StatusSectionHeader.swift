import SwiftUI

/// 상태별 섹션 머리글("밀린 일", "오늘 남은 일", "끝낸 일"): 이름과 개수.
/// `isExpanded`가 nil이면 접히지 않는 머리글이다. 값이 있으면 줄 전체가 버튼이고 오른쪽 끝에 화살표를 그린다.
/// 고정 바탕은 이 뷰가 깔지 않는다(목록의 고정 머리글이 깐다).
struct StatusSectionHeader: View {
  private let title: String
  private let count: Int
  private let isExpanded: Bool?
  private let onToggle: () -> Void

  init(_ title: String, count: Int, isExpanded: Bool? = nil, onToggle: @escaping () -> Void = {}) {
    self.title = title
    self.count = count
    self.isExpanded = isExpanded
    self.onToggle = onToggle
  }

  var body: some View {
    if let isExpanded {
      Button(action: onToggle) {
        line(chevron: isExpanded ? "chevron.down" : "chevron.right")
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(spokenLabel)
      .accessibilityValue(isExpanded ? "펼침" : "접힘")
      .accessibilityAddTraits([.isHeader, .isButton])
    } else {
      line(chevron: nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(.isHeader)
    }
  }

  private var spokenLabel: String { "\(title), \(count)개" }

  private func line(chevron: String?) -> some View {
    HStack(spacing: DesignTokens.Space.xs) {
      Text(title)
        .font(DesignTokens.Typography.label)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
        .lineLimit(1)
      Text("\(count)")
        .font(DesignTokens.Typography.caption)
        .monospacedDigit()
        .foregroundStyle(DesignTokens.Palette.textSecondary)
      Spacer(minLength: DesignTokens.Space.xs)
      if let chevron {
        Image(systemName: chevron)
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textMuted)
          .accessibilityHidden(true)
      }
    }
    .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hitTarget, alignment: .leading)
  }
}
