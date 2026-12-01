import SwiftUI

/// 화면 아래의 할 일 추가 입력. 제목 규칙은 코어가 검사하고, 거절되면 입력을 그대로 둔 채 알림이 뜬다(뷰모델이 처리).
struct AddTodoField: View {
  /// 추가에 성공하면 true. 성공해야 입력을 비운다.
  let onSubmit: (String) async -> Bool

  @State private var text = ""
  @FocusState private var isFocused: Bool

  /// 아무것도 입력하지 않은 상태(공백뿐인 입력 포함)에서는 누를 것이 없다. 제목 규칙의 검사가 아니라 빈 입력 무시다.
  private var isBlank: Bool {
    text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    VStack(spacing: 0) {
      Divider()
      HStack(spacing: DesignTokens.Space.xs) {
        TextField("할 일 추가", text: $text)
          .textFieldStyle(.plain)
          .focused($isFocused)
          .submitLabel(.done)
          .onSubmit(submit)
        Button(action: submit) {
          Image(systemName: "plus.circle.fill")
            .imageScale(.large)
            .foregroundStyle(isBlank ? Color.secondary : DesignTokens.Palette.brandBright)
        }
        .buttonStyle(.borderless)
        .disabled(isBlank)
        .accessibilityLabel("추가")
      }
      .padding(DesignTokens.Space.md)
    }
    .background(DesignTokens.Palette.canvas)
  }

  private func submit() {
    guard !isBlank else { return }
    let title = text
    Task {
      if await onSubmit(title) { text = "" }
      // 이어서 바로 다음 할 일을 적을 수 있게 한다.
      isFocused = true
    }
  }
}
