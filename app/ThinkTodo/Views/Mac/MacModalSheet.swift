#if os(macOS)
  import SwiftUI

  /// 위 막대의 카테고리·루틴·설정 아이콘이 여는 시트의 내용. 틀(폭×높이, canvas 바탕)과 모달별 몸을 고른다.
  /// 둥근 모서리와 시트 바탕은 `MacRoot`의 `.sheet`가 건다. 닫는 길은 머리의 ×와 esc뿐이다(바깥을 눌러도 닫히지 않는다).
  struct MacModalSheet: View {
    let modal: MacModal
    let screens: AppScreens
    let onClose: () -> Void

    var body: some View {
      content
        .frame(width: modal.width, height: MacModal.height)
        .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
    }

    @ViewBuilder
    private var content: some View {
      switch modal {
      case .categories:
        MacListEditModal(
          modal: modal, onClose: onClose, newItem: { screens.manage.newCategoryDraft() },
          list: { onEdit, reveal in
            CategoryListView(model: screens.manage, onEdit: onEdit, revealId: reveal)
          },
          edit: { category, onFinish in
            CategoryEditView(model: screens.manage, category: category, onClose: onFinish)
          })
      case .routines:
        MacListEditModal(
          modal: modal, onClose: onClose, newItem: { screens.manage.newRoutineDraft() },
          list: { onEdit, reveal in
            RoutineListView(model: screens.manage, onEdit: onEdit, revealId: reveal)
          },
          edit: { routine, onFinish in
            RoutineEditView(model: screens.manage, routine: routine, onClose: onFinish)
          })
      case .settings(let focus):
        // 설정은 전체 저장도 기본 단추도 없다. 칸마다 return으로 저장하고(각 칸의 `onSubmit`), esc는 저장 없이 닫는다.
        VStack(spacing: 0) {
          MacModalHeader(modal: modal, onAdd: nil, onClose: onClose)
          Hairline()
          SettingsView(model: screens.settings, focus: focus)
        }
      }
    }
  }
#endif
