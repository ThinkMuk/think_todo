#if os(macOS)
  import SwiftUI

  /// 관리 모달의 머리 줄(높이 48): 왼쪽에 제목, 오른쪽에 추가 단추(카테고리·루틴만)와 ×. 아래 구분선은 쓰는 쪽이 놓는다.
  /// × 는 esc(`cancelAction`)로도 눌린다. 시트를 닫는 길은 이 둘뿐이다.
  struct MacModalHeader: View {
    let modal: MacModal
    /// 추가 단추가 하는 일. 없으면(설정) 단추를 그리지 않는다. 목록 화면에서는 ⌘N도 이 단추를 누른다.
    var onAdd: (() -> Void)?
    let onClose: () -> Void

    var body: some View {
      HStack(spacing: DesignTokens.Space.xs) {
        Text(modal.title)
          .font(DesignTokens.Typography.heading)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: DesignTokens.Space.md)
        if let addLabel = modal.addLabel, let onAdd {
          IconButton(systemName: AppAction.add.symbolName, accessibilityLabel: addLabel, perform: onAdd)
            .keyboardShortcut("n", modifiers: .command)
        }
        IconButton(.close, perform: onClose)
          .keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, MacModal.sideInset)
      .frame(height: MacModal.headerHeight)
    }
  }

  /// 편집 화면의 머리 줄(높이 48): 왼쪽 "‹ 카테고리/루틴", 가운데 제목, 오른쪽 "저장". ×는 없다.
  /// esc는 뒤로(저장 없이), return과 ⌘return은 저장이다. 이름·제목이 비어 있으면 저장은 꺼진다.
  struct MacEditHeader: View {
    let modal: MacModal
    let isNew: Bool
    let canSave: Bool
    let onBack: () -> Void
    let onSave: () -> Void

    var body: some View {
      ZStack {
        Text(modal.editTitle(isNew: isNew) ?? "")
          .font(DesignTokens.Typography.heading)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .accessibilityAddTraits(.isHeader)
        HStack(spacing: DesignTokens.Space.xs) {
          Button(action: onBack) {
            Label(modal.backLabel ?? "", systemImage: "chevron.left")
          }
          .buttonStyle(.app(.plain, size: .compact))
          .keyboardShortcut(.cancelAction)
          Spacer(minLength: DesignTokens.Space.md)
          Button("저장", action: onSave)
            .buttonStyle(.app(.primary, size: .compact))
            .keyboardShortcut(.defaultAction)
            .disabled(!canSave)
        }
      }
      .padding(.horizontal, MacModal.sideInset)
      .frame(height: MacModal.headerHeight)
      // 여러 줄 메모에서도 저장할 수 있게 ⌘return을 보이지 않는 단추로 받는다.
      .background {
        Button("저장", action: onSave)
          .keyboardShortcut(.return, modifiers: .command)
          .disabled(!canSave)
          .opacity(0)
          .frame(width: 0, height: 0)
          .accessibilityHidden(true)
      }
    }
  }

  /// 편집 화면 맨 아래의 삭제 단추(기존 항목에만 놓는다). 누르면 확인 대화상자(`confirmationDialog`)가 위에 뜨고, 확인해야 `onDelete`를 부른다.
  /// 시트를 또 열지 않는다: 확인은 시스템 대화상자 하나뿐이다.
  struct MacDeleteButton: View {
    let dialogTitle: String
    let confirmTitle: String
    var message: String?
    let onDelete: () -> Void

    @State private var isConfirming = false

    var body: some View {
      Button { isConfirming = true } label: {
        Label(AppAction.delete.title, systemImage: AppAction.delete.symbolName)
      }
      .buttonStyle(.app(.destructive, size: .medium))
      .frame(maxWidth: .infinity, alignment: .leading)
      .confirmationDialog(dialogTitle, isPresented: $isConfirming, titleVisibility: .visible) {
        Button(confirmTitle, role: .destructive, action: onDelete)
        // 앱에 한국어 지역화가 없어 시스템 기본 취소 단추가 "Cancel"로 뜨므로 직접 둔다.
        Button("취소", role: .cancel) {}
      } message: {
        if let message { Text(message) }
      }
    }
  }

  /// 카테고리·루틴 모달의 몸: 목록과 편집 화면이 한 모달 안에서 `ManageEditFlow` 하나로 바뀐다(페이드 0.15초).
  /// 목록의 머리에는 제목·추가·×, 편집의 머리에는 ‹ 목록·제목·저장이 있고 둘 다 아래에 구분선이 있다.
  /// 시트를 또 열지 않는다. 그래서 편집 화면 위에는 확인 대화상자(`confirmationDialog`)만 올라올 수 있다.
  struct MacListEditModal<Item: Identifiable, ListContent: View, EditContent: View>: View {
    let modal: MacModal
    let onClose: () -> Void
    /// 머리의 추가 단추와 ⌘N이 여는 빈 초안.
    let newItem: () -> Item
    /// 목록 화면. 줄을 누르면 `onEdit`을 부르고, 편집에서 돌아오면 `reveal`의 줄로 스크롤한다.
    @ViewBuilder let list: (_ onEdit: @escaping (Item) -> Void, _ reveal: Item.ID?) -> ListContent
    /// 편집 화면. 저장했거나 뒤로 가면 `onFinish`를 부른다.
    @ViewBuilder let edit: (_ item: Item, _ onFinish: @escaping () -> Void) -> EditContent

    @State private var flow = ManageEditFlow<Item>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
      ZStack {
        if let item = flow.editing {
          edit(item) { flow.finish() }
            .id(item.id)
            .transition(.opacity)
        } else {
          VStack(spacing: 0) {
            MacModalHeader(modal: modal, onAdd: { flow.edit(newItem()) }, onClose: onClose)
            Hairline()
            list({ flow.edit($0) }, flow.reveal)
          }
          .transition(.opacity)
        }
      }
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: flow.isEditing)
      // 편집 중에는 시스템이 시트를 닫지 못하게 한다. esc는 편집 머리의 뒤로 단추가 받는다.
      .interactiveDismissDisabled(flow.isEditing)
    }
  }
#endif
