import SwiftUI

/// 카드 안 입력 행: 왼쪽 이름, 오른쪽 값이나 조절 장치. 최소 높이 Size.hitTarget(44).
/// 켜기 스위치·시각 고르개는 시스템 컨트롤이 이름을 같이 그리므로 `formRowStyle()`만 붙여 같은 글꼴·높이로 맞춘다
/// (이름을 두 번 읽지 않게).
struct FormRow<Trailing: View>: View {
  private let title: String
  private let trailing: Trailing

  init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
    self.title = title
    self.trailing = trailing()
  }

  var body: some View {
    HStack(spacing: DesignTokens.Space.sm) {
      Text(title)
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textPrimary)
      Spacer(minLength: DesignTokens.Space.sm)
      trailing
    }
    .frame(minHeight: DesignTokens.Size.hitTarget)
  }
}

/// 카드 위나 안의 작은 이름표("색", "요일", "서버" 같은 묶음 이름). label 글꼴, textSecondary.
struct FormCaption: View {
  private let title: String

  init(_ title: String) {
    self.title = title
  }

  var body: some View {
    Text(title)
      .font(DesignTokens.Typography.label)
      .foregroundStyle(DesignTokens.Palette.textSecondary)
      .accessibilityAddTraits(.isHeader)
  }
}

extension View {
  /// `FormRow`와 같은 글꼴·글자색·최소 높이. 이름을 스스로 그리는 `Toggle`·`DatePicker`에 쓴다.
  func formRowStyle() -> some View {
    font(DesignTokens.Typography.body)
      .foregroundStyle(DesignTokens.Palette.textPrimary)
      .frame(minHeight: DesignTokens.Size.hitTarget)
  }
}

/// 카테고리 고르기 행: 왼쪽 "카테고리", 오른쪽에 고른 카테고리 색 점과 메뉴. 상세와 루틴 편집이 같이 쓴다.
/// 점은 `surface` 위에 놓이므로 그 면 기준으로 색을 보정한다(카드는 `.surface`로 그린다).
/// `selection`이 목록에 없는 값이어도(지워진 카테고리) 점은 미분류 색이고, 값은 사용자가 바꾸기 전까지 그대로다.
struct CategoryPickerRow: View {
  private let categories: [TodoCategory]
  @Binding private var selection: UUID?

  init(categories: [TodoCategory], selection: Binding<UUID?>) {
    self.categories = categories
    _selection = selection
  }

  var body: some View {
    FormRow("카테고리") {
      HStack(spacing: DesignTokens.Space.xs) {
        Circle()
          .fill(markColor)
          .frame(width: 12, height: 12)
          .accessibilityHidden(true)
        Picker("카테고리", selection: $selection) {
          Text("미분류").tag(UUID?.none)
          ForEach(categories) { category in
            Text(category.name).tag(UUID?.some(category.id))
          }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .font(DesignTokens.Typography.body)
        .tint(DesignTokens.Palette.brandBright)
      }
    }
  }

  private var markColor: Color {
    let chosen = categories.first { $0.id == selection }
    return DesignTokens.categoryMarkColor(forHex: chosen?.color, on: DesignTokens.Palette.Hex.surface)
  }
}
