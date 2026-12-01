import SwiftUI

/// 섹션 머리글의 +를 누르면 그 섹션 맨 아래에 열리는 입력 줄. 모양은 아래 입력창과 같은 `QuickAddField`다.
/// 열리면 바로 포커스가 간다. return으로 추가하면 줄을 열어 둔 채 비워 이어서 적게 하고,
/// 빈 입력으로 return하거나, 적은 것이 없는 채로 포커스를 잃으면 `onClose`로 스스로 닫힌다.
/// 적은 글자가 있으면 포커스를 잃어도 열어 둔다(추가가 거절돼 알림이 뜰 때 글자를 잃지 않게).
struct SectionAddRow: View {
  /// 카테고리 이름. nil이면 미분류 섹션. 자리 표시 글자("운동에 할 일 추가")에 쓴다.
  let categoryName: String?
  /// 제목을 받아 이 섹션의 카테고리로 추가하고, 성공하면 true. 성공해야 입력을 비운다.
  let onSubmit: (String) async -> Bool
  let onClose: () -> Void

  @State private var text = ""
  @FocusState private var isFocused: Bool
  /// 추가 중에는 return 때문에 생기는 포커스 풀림을 "닫기"로 보지 않는다(곧 다시 포커스를 준다).
  @State private var isSubmitting = false

  var body: some View {
    QuickAddField(
      AddCategory.sectionAddLabel(categoryName: categoryName), text: $text, focus: $isFocused,
      onBlankSubmit: onClose, onSubmit: submit
    )
    .padding(.vertical, DesignTokens.Space.xxs)
    .onAppear {
      #if os(macOS)
        // 맥의 목록 행은 나타난 직후에는 포커스가 붙지 않을 때가 있어 한 박자 기다린다.
        Task {
          try? await Task.sleep(for: .milliseconds(100))
          isFocused = true
        }
      #else
        isFocused = true
      #endif
    }
    .onChange(of: isFocused) { _, focused in
      let isBlank = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      if !focused && !isSubmitting && isBlank { onClose() }
    }
  }

  private func submit() {
    let title = text
    isSubmitting = true
    Task {
      if await onSubmit(title) { text = "" }
      // 이어서 바로 다음 할 일을 적을 수 있게 한다.
      isFocused = true
      isSubmitting = false
    }
  }
}
