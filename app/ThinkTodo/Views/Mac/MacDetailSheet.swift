#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 오늘 칸에서 행을 눌러 여는 할 일 상세 시트의 내용. 고른 할 일의 모델과 값을 `AppScreens`에서 읽어 `TodoDetailView`로 그린다.
  /// 틀(폭 480, 높이는 내용에 맞춰 520까지, `surface` 바탕)은 `TodoDetailView`가 갖고, 둥근 모서리와 시트 바탕은 `MacRoot`의 `.sheet`가 건다.
  /// 고른 할 일이 사라지면(삭제, 미루기, 동기화) 읽기가 nil이라 빈 면만 남고, 선택은 부르는 쪽(`MacRoot`)이 지워 시트가 내려간다.
  struct MacDetailSheet: View {
    let screens: AppScreens
    let selection: MacSelection
    /// 저장한 뒤 시트를 내린다(선택을 지운다).
    let onClose: () -> Void

    var body: some View {
      Group {
        if let model = screens.model(for: selection), let todo = screens.todo(for: selection) {
          // `.id`가 없으면 다른 할 일로 바꿔 끼울 때 앞 뷰의 입력값이 남고 저장도 돌지 않는다.
          // 있으면 앞 뷰가 사라지며 저장하고, 새 뷰는 새 값으로 시작한다.
          TodoDetailView(
            model: model, todo: todo, makePostponeMonth: { screens.makePostponeMonth(showing: $0) }, onClose: onClose
          )
          .id(todo.id)
        } else {
          DesignTokens.Palette.surface
            .frame(width: TodoDetailView.macSheetWidth, height: TodoDetailView.macSheetMaxHeight)
        }
      }
      .accessibilityElement(children: .contain)
      .accessibilityLabel(Self.accessibilityLabel)
    }

    /// 시트의 접근성 이름(AX 테스트가 시트를 이 이름으로 찾는다).
    static let accessibilityLabel = "할 일 상세"
  }
#endif
