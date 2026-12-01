#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 맨 오른쪽 상세 자리(폭 280). 고른 할 일의 모델과 값을 `AppScreens`에서 읽어 `TodoDetailView`로 그린다.
  /// 고른 할 일이 사라지면(삭제, 미루기, 동기화) 읽기가 nil이라 빈 자리만 남고, 선택은 부르는 쪽(`MacRoot`)이 지운다.
  /// 좁은 창·보통 창에서는 이 칸이 다음 날 칸을 대신하므로, 어느 날의 할 일인지 위에 한 줄로 알린다.
  struct MacDetailSlot: View {
    let screens: AppScreens
    @Binding var selection: MacSelection?
    let layout: MacLayout

    var body: some View {
      if let current = selection, let model = screens.model(for: current), let todo = screens.todo(for: current) {
        VStack(alignment: .leading, spacing: 0) {
          if layout.tier != .wide {
            Text(MacText.fullDay(todo.date))
              .font(DesignTokens.Typography.caption)
              .foregroundStyle(DesignTokens.Palette.textSecondary)
              .padding(.horizontal, DesignTokens.Space.md)
              .padding(.top, DesignTokens.Space.md)
              .padding(.bottom, DesignTokens.Space.sm)
              .accessibilityHidden(true)
          }
          // `.id`가 없으면 다른 할 일로 바꿔 끼울 때 앞 뷰의 입력값이 남고 저장도 돌지 않는다.
          // 있으면 앞 뷰가 사라지며 저장하고, 새 뷰는 새 값으로 시작한다.
          TodoDetailView(model: model, todo: todo) { selection = nil }
            .id(todo.id)
        }
      } else {
        Color.clear
      }
    }
  }
#endif
