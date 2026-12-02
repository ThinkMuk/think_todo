import SwiftUI

/// 카드 안 입력 행: 왼쪽 이름, 오른쪽 값이나 조절 장치. 최소 높이 Size.hitTarget(터치 44, 맥 32).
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

  /// 카드 안의 시스템 `Toggle`. iOS의 스위치는 카드 안쪽 여백의 오른쪽 끝(구분선·날짜 칸의 끝)보다 2pt 밖으로 나와 그만큼 안으로 당긴다
  /// (2x·3x 화면에서 모두 2pt로 재 봤다). 맥은 그대로다.
  func formToggleStyle() -> some View {
    #if os(iOS)
      formRowStyle().padding(.trailing, 2)
    #else
      formRowStyle()
    #endif
  }
}

/// 카테고리 고르기 행: 왼쪽 "카테고리", 오른쪽에 고른 카테고리 색 점·이름·위아래 화살표. 상세와 루틴 편집이 같이 쓴다.
/// 점은 `surface` 위에 놓이므로 그 면 기준으로 색을 보정한다(카드는 `.surface`로 그린다).
/// `selection`이 목록에 없는 값이어도(지워진 카테고리) 점은 미분류 색이고, 값은 사용자가 바꾸기 전까지 그대로다.
///
/// iOS는 행 전체(높이 44 이상, 가로 끝까지)가 메뉴 버튼이다. 시스템 `Picker(.menu)`는 행 가운데 작은 영역만 눌려
/// 가장자리를 눌러도 열리도록 `Menu`에 직접 그린 라벨을 쓴다. 맥은 시스템 팝업 버튼이 이미 제 영역 전체가 눌려 그대로 둔다.
struct CategoryPickerRow: View {
  private let categories: [TodoCategory]
  @Binding private var selection: UUID?

  init(categories: [TodoCategory], selection: Binding<UUID?>) {
    self.categories = categories
    _selection = selection
  }

  var body: some View {
    #if os(iOS)
      Menu {
        // 메뉴 안의 `Picker`는 고른 항목에 체크 표시가 붙는 목록으로 그려진다.
        Picker("카테고리", selection: $selection) {
          Text("미분류").tag(UUID?.none)
          ForEach(categories) { category in
            Text(category.name).tag(UUID?.some(category.id))
          }
        }
      } label: {
        rowLabel
      }
      .menuOrder(.fixed)
      .buttonStyle(.plain)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("카테고리")
      .accessibilityValue(chosenName)
      // `.ignore`로 묶으면 `Menu`의 버튼 특성이 빠질 수 있어 명시한다.
      .accessibilityAddTraits(.isButton)
    #else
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
    #endif
  }

  #if os(iOS)
    /// 왼쪽 이름, 오른쪽 점·고른 이름·위아래 화살표. 빈 곳까지 눌리도록 `contentShape`로 영역 전체를 잡는다.
    private var rowLabel: some View {
      HStack(spacing: DesignTokens.Space.sm) {
        Text("카테고리")
          .font(DesignTokens.Typography.body)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
        Spacer(minLength: DesignTokens.Space.sm)
        Circle()
          .fill(markColor)
          .frame(width: 12, height: 12)
        Text(chosenName)
          .font(DesignTokens.Typography.body)
          .foregroundStyle(DesignTokens.Palette.brandBright)
          .lineLimit(1)
          .truncationMode(.tail)
        Image(systemName: "chevron.up.chevron.down")
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.brandBright)
      }
      .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hitTarget, alignment: .leading)
      .contentShape(Rectangle())
    }
  #endif

  /// 고른 카테고리 이름. 고른 값이 없거나 목록에 없으면 "미분류".
  private var chosenName: String {
    categories.first { $0.id == selection }?.name ?? "미분류"
  }

  private var markColor: Color {
    let chosen = categories.first { $0.id == selection }
    return DesignTokens.categoryMarkColor(forHex: chosen?.color, on: DesignTokens.Palette.Hex.surface)
  }
}
