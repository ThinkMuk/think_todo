import SwiftUI
import ThinkTodoCore

/// 카테고리 이름과 색을 고친다. 시트 안에서 열리고, 저장하면 닫힌다.
/// 이름 길이와 색 형식은 코어가 검사하고, 거절하면 알림만 뜨고 시트는 열려 있다.
struct CategoryEditView: View {
  let model: ManageViewModel
  /// 시트를 열 때 받은 값. 저장은 여기서 사용자가 바꾼 칸만 반영한다(그 사이 동기화로 들어온 다른 기기의 변경을 되돌리지 않게).
  let original: TodoCategory
  @State private var draft: TodoCategory
  /// 열 때 이미 있던 카테고리인가. 열 때 한 번만 정한다(`init`은 부모가 다시 그릴 때마다 불리지만 `State`의 처음 값만 쓰인다).
  /// 열린 뒤 다른 기기가 지워도 새로 만들기로 바뀌어 지워진 것을 되살리지 않게 한다.
  @State private var existedWhenOpened: Bool
  @Environment(\.dismiss) private var dismiss

  init(model: ManageViewModel, category: TodoCategory) {
    self.model = model
    original = category
    _draft = State(initialValue: category)
    _existedWhenOpened = State(initialValue: model.categories.contains { $0.id == category.id })
  }

  private var isNew: Bool { !model.categories.contains { $0.id == draft.id } }

  var body: some View {
    ScrollView {
      SurfaceCard {
        VStack(alignment: .leading, spacing: DesignTokens.Space.md) {
          UnderlineField("이름", text: $draft.name)
          VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
            FormCaption("색")
            colorChoices
          }
        }
      }
      .padding(DesignTokens.Space.md)
    }
    #if os(iOS)
      .scrollDismissesKeyboard(.interactively)
    #endif
    .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    .navigationTitle(isNew ? "새 카테고리" : "카테고리")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("취소") { dismiss() }
          .toolbarTextButton(.regular)
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("저장") {
          Task { if await model.save(category: draft, editing: existedWhenOpened ? original : nil) { dismiss() } }
        }
        .toolbarTextButton(.primary)
      }
    }
    .manageErrorAlert(model)
    #if os(macOS)
      // 포인터 밀도(칸 30)라 내용이 낮아졌다. 폭은 그대로 두고 최소 높이만 줄인다(넘치면 스크롤).
      .frame(minWidth: 400, minHeight: 220)
    #endif
  }

  /// 여섯 색. 칸마다 `hitTarget` 터치 영역(터치 44, 맥 30)에 색 원(`swatch`: 터치 28, 맥 18)을 놓고,
  /// 고른 색은 바깥 고리(`controlCompact`)와 체크로 보인다(색만으로 구분하지 않는다).
  private var colorChoices: some View {
    HStack(spacing: 0) {
      ForEach(DesignTokens.categoryPalette) { choice in
        let isSelected = draft.color == choice.hex
        Button { draft.color = choice.hex } label: {
          Circle()
            // 카드는 surface 면이라 그 면 기준으로 색을 보정한다(목록의 점과 같은 색으로 보이게).
            .fill(DesignTokens.categoryMarkColor(forHex: choice.hex, on: DesignTokens.Palette.Hex.surface))
            .frame(width: DesignTokens.Density.current.swatch, height: DesignTokens.Density.current.swatch)
            .overlay {
              if isSelected {
                Image(systemName: "checkmark")
                  .font(.system(size: DesignTokens.Density.current.swatchGlyph, weight: .bold))
                  .foregroundStyle(DesignTokens.Palette.canvas)
              }
            }
            .overlay {
              if isSelected {
                Circle()
                  .stroke(DesignTokens.Palette.textPrimary, lineWidth: 2)
                  .frame(width: DesignTokens.Size.controlCompact, height: DesignTokens.Size.controlCompact)
              }
            }
            .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
  }
}
