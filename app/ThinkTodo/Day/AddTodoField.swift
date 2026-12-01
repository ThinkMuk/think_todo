import SwiftUI
import ThinkTodoCore

/// 화면 아래의 할 일 추가 입력. 제목 규칙은 코어가 검사하고, 거절되면 입력을 그대로 둔 채 알림이 뜬다(뷰모델이 처리).
/// 왼쪽의 카테고리 칩(`CategoryChip`)으로 넣을 카테고리를 고른다(처음엔 미분류). 고른 값은 쓰는 쪽이 들고 있다.
/// 입력 글자와 포커스는 이 뷰가 갖고, 모양은 `QuickAddField`가 그린다. 바탕은 canvas다.
/// `focusRequest`가 켜지면(딥링크) 입력칸에 포커스를 주고 요청을 끈다.
struct AddTodoField: View {
  /// 칩 메뉴에 보일 카테고리(삭제되지 않은 것 전부).
  let categories: [TodoCategory]
  @Binding var categoryId: UUID?
  /// "입력칸에 포커스를 주어 달라"는 요청. 받으면 끈다. 이 요청을 받지 않는 화면은 `.constant(false)`.
  let focusRequest: Binding<Bool>
  /// 제목과 카테고리(칩에서 고른 값, 없는 카테고리면 nil)를 받아 추가하고, 성공하면 true. 성공해야 입력을 비운다.
  let onSubmit: (String, UUID?) async -> Bool

  /// 요청을 받은 뒤 포커스를 주기까지 기다리는 시간. 탭이 바뀌고 입력칸이 자리 잡은 뒤여야 포커스가 붙는다
  /// (앱이 막 뜰 때도 같다).
  private static let focusDelay: Duration = .milliseconds(350)

  @State private var text = ""
  @FocusState private var isFocused: Bool
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    HStack(spacing: DesignTokens.Space.xs) {
      CategoryChip(categories: categories, selection: $categoryId)
      QuickAddField(text: $text, focus: $isFocused, onSubmit: submit)
    }
    .padding(.horizontal, DesignTokens.Space.md)
    .padding(.vertical, DesignTokens.Space.xs)
    .background(DesignTokens.Palette.canvas)
    .onChange(of: focusRequest.wrappedValue, initial: true) { _, _ in focusIfRequested() }
    // 잠금화면에서 열리면 요청이 먼저 오고 화면은 나중에 활성이 된다. 활성이 된 뒤에 포커스를 준다.
    .onChange(of: scenePhase) { _, _ in focusIfRequested() }
  }

  private func focusIfRequested() {
    guard focusRequest.wrappedValue, scenePhase == .active else { return }
    focusRequest.wrappedValue = false
    Task {
      try? await Task.sleep(for: Self.focusDelay)
      isFocused = true
    }
  }

  private func submit() {
    let title = text
    // 지워진 카테고리를 고른 채로 두었으면 미분류로 넣는다(없는 id로 할 일을 만들지 않는다).
    let target = AddCategory.resolved(categoryId, in: categories)
    Task {
      if await onSubmit(title, target) { text = "" }
      // 이어서 바로 다음 할 일을 적을 수 있게 한다.
      isFocused = true
    }
  }
}
