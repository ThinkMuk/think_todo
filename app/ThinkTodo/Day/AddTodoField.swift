import SwiftUI

/// 화면 아래의 할 일 추가 입력. 제목 규칙은 코어가 검사하고, 거절되면 입력을 그대로 둔 채 알림이 뜬다(뷰모델이 처리).
/// 입력 글자와 포커스는 이 뷰가 갖고, 모양은 `QuickAddField`가 그린다. 바탕은 canvas다.
struct AddTodoField: View {
  /// 추가에 성공하면 true. 성공해야 입력을 비운다.
  let onSubmit: (String) async -> Bool

  @State private var text = ""
  @FocusState private var isFocused: Bool

  var body: some View {
    QuickAddField(text: $text, focus: $isFocused, onSubmit: submit)
      .padding(.horizontal, DesignTokens.Space.md)
      .padding(.vertical, DesignTokens.Space.xs)
      .background(DesignTokens.Palette.canvas)
  }

  private func submit() {
    let title = text
    Task {
      if await onSubmit(title) { text = "" }
      // 이어서 바로 다음 할 일을 적을 수 있게 한다.
      isFocused = true
    }
  }
}
