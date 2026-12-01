import SwiftUI
import ThinkTodoCore

/// 하루 목록: 카테고리별 할 일, 루틴 후보, 아래의 추가 입력. 오늘 화면, 달력의 고른 날, 맥의 가운데 칸이 같이 쓴다.
/// 내비게이션 컨테이너와 날짜 이동은 쓰는 쪽이 준다(읽기도 `AppScreens`가 한다).
///
/// 행을 누르면: 선택 바인딩이 없으면 `NavigationLink(value: todo.id)`(쓰는 쪽이 `navigationDestination(for: UUID.self)`를 건다),
/// 있으면 `selection`에 id가 들어간다(`List(selection:)`, 맥의 오른쪽 상세 칸).
///
/// `header`는 목록의 첫 줄, `footer`는 마지막 줄로 그린다(구분선·배경 없음, 선택되지 않는다).
/// 달력 화면(iOS)이 월 달력을 `header`에 넣어 달력과 목록이 같이 스크롤되게 한다.
struct DayListView<Header: View, Footer: View>: View {
  let model: DayViewModel
  private let selection: Binding<UUID?>?
  /// 선택 바인딩이 있을 때 지금 고른 행. 바인딩을 본문에서 읽지 않고 만들 때 한 번 읽어 둔다
  /// (쓰는 쪽이 고르는 값이 바뀔 때마다 이 뷰를 다시 만들어 주므로, 표시가 늘 새 값을 따른다).
  private let selectedID: UUID?
  private let header: Header
  private let footer: Footer
  /// `header`에 내용이 있는지. 있으면 빈 화면 안내를 목록 위에 덮지 않고 머리글 아래 줄로 둔다(달력이 가려지지 않게).
  private let hasHeader: Bool
  /// 아래 입력창에 포커스를 주어 달라는 요청(딥링크). 오늘 화면만 `requestingAddFocus(_:)`로 건다.
  private var addFocusRequest: Binding<Bool> = .constant(false)
  /// 위 화면(빠른 메모 시트)이 떠 있어 오류 알림을 미뤄야 하는지(`PhoneRoot`가 건다).
  @Environment(\.defersErrorAlert) private var defersErrorAlert
  #if os(iOS)
    @State private var editMode = EditMode.inactive
  #endif
  /// 아래 입력창의 카테고리 칩에서 고른 값(nil이면 미분류). 화면이 살아 있는 동안 남는다.
  @State private var chipSelection: UUID?
  /// 머리글의 +로 입력 줄이 열려 있는 섹션. 한 번에 하나만 열린다.
  @State private var addTarget: AddTarget?

  /// 입력 줄이 열린 섹션을 가리키는 값. `categoryId`가 nil이면 미분류 섹션이라, 옵셔널로 "열린 곳 없음"과 구분한다.
  private struct AddTarget: Equatable {
    let categoryId: UUID?
  }

  /// 줄 사이 구분선의 왼쪽 들여쓰기: 체크 칸 폭과 그 오른쪽 간격(`ComponentGallery`의 행 구분선과 같다).
  private static var hairlineInset: CGFloat { DesignTokens.Size.hitTarget + DesignTokens.Space.sm }

  init(
    model: DayViewModel, @ViewBuilder header: () -> Header = { EmptyView() },
    @ViewBuilder footer: () -> Footer = { EmptyView() }
  ) {
    self.model = model
    selection = nil
    selectedID = nil
    self.header = header()
    self.footer = footer()
    hasHeader = Header.self != EmptyView.self
  }

  init(
    model: DayViewModel, selection: Binding<UUID?>, @ViewBuilder header: () -> Header = { EmptyView() },
    @ViewBuilder footer: () -> Footer = { EmptyView() }
  ) {
    self.model = model
    self.selection = selection
    selectedID = selection.wrappedValue
    self.header = header()
    self.footer = footer()
    hasHeader = Header.self != EmptyView.self
  }

  /// 아래 입력창이 `request`를 받아 포커스를 주게 한다(받으면 끈다). 오늘 화면만 건다.
  func requestingAddFocus(_ request: Binding<Bool>) -> Self {
    var copy = self
    copy.addFocusRequest = request
    return copy
  }

  var body: some View {
    ScrollViewReader { proxy in
      content
        // 입력 줄이 열리거나(또 그 섹션에 할 일이 늘어 줄이 아래로 밀리면) 줄이 아래 입력창에 가리지 않게 보이는 곳까지 올린다.
        .onChange(of: addScrollKey) { _, key in
          guard let key else { return }
          Task {
            // 줄이 목록에 들어가 자리 잡은 다음에 옮긴다.
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation { proxy.scrollTo(Self.addRowID(key.target.categoryId), anchor: .bottom) }
          }
        }
    }
  }

  /// 입력 줄이 열린 섹션과 그 섹션의 할 일 수. 이 값이 바뀌면 입력 줄 위치가 바뀐 것이다.
  private struct AddScrollKey: Equatable {
    let target: AddTarget
    let count: Int
  }

  private var addScrollKey: AddScrollKey? {
    guard let addTarget else { return nil }
    let count = model.snapshot.groups.first { $0.category?.id == addTarget.categoryId }?.todos.count ?? 0
    return AddScrollKey(target: addTarget, count: count)
  }

  private static func addRowID(_ categoryId: UUID?) -> String {
    "section-add-\(categoryId?.uuidString ?? "none")"
  }

  private var content: some View {
    list
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      #if os(iOS)
        .environment(\.editMode, $editMode)
      #endif
      .overlay {
        // 날짜를 막 바꾸어 아직 읽는 중일 때(스냅샷 날짜가 다를 때)는 빈 화면 안내를 띄우지 않는다.
        // 머리글이 있으면 안내는 목록 안의 줄로 그린다.
        if isEmpty && !hasHeader {
          emptyState
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        AddTodoField(
          categories: model.categories, categoryId: $chipSelection, focusRequest: addFocusRequest
        ) { title, categoryId in
          await model.addTodo(title: title, categoryId: categoryId)
        }
      }
      // 순서를 바꾸는 동안에는 열린 입력 줄을 닫는다(머리글의 +도 이때는 숨는다).
      // 날짜가 바뀌면 열어 둔 입력 줄을 닫는다(다른 날에 잘못 넣지 않게).
      .onChange(of: model.date) { _, _ in addTarget = nil }
      .onChange(of: isReordering) { _, reordering in
        if reordering { addTarget = nil }
      }
      // 입력 줄이 열린 섹션이 사라지면(마지막 할 일을 지움, 동기화) 입력 줄도 닫는다.
      .onChange(of: model.snapshot.groups.map { $0.category?.id }) { _, ids in
        if let addTarget, !ids.contains(addTarget.categoryId) { self.addTarget = nil }
      }
      // 스택 바깥에 칠하면 스택 루트의 시스템 배경이 가린다. 내용을 창 전체로 늘리고 안전 영역까지 칠한다.
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background { DesignTokens.Palette.canvas.ignoresSafeArea() }
      #if os(iOS)
        .toolbar {
          // 목록 순서를 바꾸는 손잡이는 편집 모드에서만 나온다.
          ToolbarItem(placement: .primaryAction) {
            let action = editMode.isEditing ? AppAction.reorderDone : AppAction.reorder
            Button(action.title) {
              editMode = editMode.isEditing ? .inactive : .active
            }
            .toolbarTextButton(editMode.isEditing ? .primary : .regular)
            .accessibilityLabel(action.accessibilityLabel)
          }
        }
      #endif
      // 빠른 메모 시트가 떠 있는 동안은 알림을 미룬다. 시트 밑에서 알림이 뜨려 하면 SwiftUI가 시트를 닫아 적던 글을 잃는다.
      // 시트가 닫힌 뒤에도 오류가 남아 있으면 그때 뜬다.
      .alert(
        "문제가 생겼어요",
        isPresented: Binding(
          get: { model.errorMessage != nil && !defersErrorAlert }, set: { if !$0 { model.dismissError() } })
      ) {
        Button("확인", role: .cancel) {}
      } message: {
        Text(model.errorMessage ?? "")
      }
  }

  /// 선택 바인딩이 있을 때만 `List(selection:)`로 그린다(iOS의 `NavigationLink` 행은 선택과 섞이면 동작이 달라진다).
  @ViewBuilder
  private var list: some View {
    if let selection {
      List(selection: selection) { rows }
    } else {
      List { rows }
    }
  }

  @ViewBuilder
  private var rows: some View {
    header
      .listRowInsets(EdgeInsets())
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
      .selectionDisabled()

    if isEmpty && hasHeader {
      emptyRow
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .selectionDisabled()
    }

    ForEach(model.snapshot.groups, id: \.category?.id) { group in
      Section {
        ForEach(group.todos) { todo in
          row(todo, colorHex: group.category?.color, isLast: todo.id == group.todos.last?.id)
            .swipeActions(edge: .leading) {
              Button {
                Task { await model.postpone(todo.id, to: todo.date.adding(days: 1)) }
              } label: {
                // 스와이프 버튼은 아이콘만 그린다. 이름은 `Label`의 제목이 접근성 이름이 된다.
                Label(AppAction.postponeTomorrow.accessibilityLabel, systemImage: AppAction.postponeTomorrow.symbolName)
                  .labelStyle(.iconOnly)
              }
              .tint(DesignTokens.Palette.brand)
            }
            .swipeActions(edge: .trailing) {
              Button(role: .destructive) {
                Task { await model.delete(todo.id) }
              } label: {
                Label(AppAction.delete.accessibilityLabel, systemImage: AppAction.delete.symbolName)
                  .labelStyle(.iconOnly)
              }
              // 스와이프 버튼의 아이콘은 시스템이 흰색으로 그려 색을 못 바꾼다. 밝은 danger 바탕에는 대비가 3:1 아래라
              // 디자인의 삭제 버튼 바탕(dangerSoft)을 쓴다.
              .tint(DesignTokens.Palette.dangerSoft)
            }
            .contextMenu {
              menuButton(.postponeTomorrow) { Task { await model.postpone(todo.id, to: todo.date.adding(days: 1)) } }
              menuButton(.delete, role: .destructive) { Task { await model.delete(todo.id) } }
            }
            .listRowInsets(Self.rowInsets)
            .listRowSeparator(.hidden)
            .listRowBackground(DesignTokens.Palette.canvas)
        }
        .onDelete { offsets in
          let ids = offsets.map { group.todos[$0].id }
          Task { for id in ids { await model.delete(id) } }
        }
        .onMove { source, destination in
          Task { await model.moveTodos(categoryId: group.category?.id, from: source, to: destination) }
        }

        // 머리글의 +로 연 입력 줄. 이 섹션의 카테고리로 추가한다. 순서 편집 중에는 열려 있지 않다.
        if addTarget == AddTarget(categoryId: group.category?.id) {
          SectionAddRow(
            categoryName: group.category?.name,
            onSubmit: { title in await model.addTodo(title: title, categoryId: group.category?.id) },
            onClose: {
              // 다른 섹션의 +로 옮겨 간 뒤에 앞 줄의 포커스 풀림이 늦게 와도 새로 연 줄을 닫지 않는다.
              if addTarget == AddTarget(categoryId: group.category?.id) { addTarget = nil }
            }
          )
          .id(Self.addRowID(group.category?.id))
          .listRowInsets(Self.rowInsets)
          .listRowSeparator(.hidden)
          .listRowBackground(DesignTokens.Palette.canvas)
          .selectionDisabled()
          .moveDisabled(true)
          .deleteDisabled(true)
        }
      } header: {
        PinnedSectionHeader {
          // + 버튼은 머리글 묶음(`CategorySectionHeader`의 접근성 요소) 밖, 그 옆에 둔다.
          HStack(spacing: 0) {
            CategorySectionHeader(
              name: group.category?.name, colorHex: group.category?.color,
              done: group.todos.filter(\.isDone).count, total: group.todos.count,
              background: DesignTokens.Palette.Hex.canvas)
            SectionAddButton(categoryName: group.category?.name, isVisible: !isReordering) {
              addTarget = AddTarget(categoryId: group.category?.id)
            }
          }
        }
        .listRowInsets(Self.rowInsets)
      }
    }

    if !model.snapshot.candidates.isEmpty {
      Section {
        ForEach(model.snapshot.candidates) { routine in
          CandidateRow(
            routine: routine,
            onAccept: { Task { await model.accept(routine) } },
            onSkip: { Task { await model.skip(routine) } }
          )
          .listRowInsets(Self.rowInsets)
          .listRowSeparator(.hidden)
          .listRowBackground(DesignTokens.Palette.canvas)
          // 후보 행도 `Routine.id`로 자동 태그되어 선택될 수 있다. 선택되면 상세 칸이 낯선 id를 받으므로 막는다.
          .selectionDisabled()
        }
      } header: {
        // 카테고리 머리글과 같은 글꼴·간격. 후보는 완료 개념이 없어 개수는 보이지 않는다.
        PinnedSectionHeader {
          CategorySectionHeader(
            name: "루틴 후보", colorHex: nil, done: 0, total: 0, background: DesignTokens.Palette.Hex.canvas)
        }
        .listRowInsets(Self.rowInsets)
      }
    }

    footer
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
      .selectionDisabled()
  }

  /// 행 좌우 안쪽 여백 16(선택 면이 좌우로 8 더 나오므로 부모 여백은 8 이상이어야 한다).
  private static var rowInsets: EdgeInsets {
    EdgeInsets(top: 0, leading: DesignTokens.Space.md, bottom: 0, trailing: DesignTokens.Space.md)
  }

  /// 길게 눌러 여는 메뉴의 항목. iOS의 컨텍스트 메뉴는 `.iconOnly`를 무시하고 글자와 아이콘을 함께 그리므로(시뮬레이터에서 확인),
  /// 처음부터 글자+아이콘으로 쓴다. iOS는 설명이 있는 접근성 이름("내일로 미루기"), 맥은 짧은 제목("내일로")이다.
  @ViewBuilder
  private func menuButton(_ action: AppAction, role: ButtonRole? = nil, perform: @escaping () -> Void) -> some View {
    Button(role: role, action: perform) {
      #if os(iOS)
        Label(action.accessibilityLabel, systemImage: action.symbolName)
      #else
        Label(action.title, systemImage: action.symbolName)
      #endif
    }
  }

  @ViewBuilder
  private func row(_ todo: Todo, colorHex: String?, isLast: Bool) -> some View {
    let content = TodoRow(todo: todo, colorHex: colorHex, isSelected: selectedID == todo.id) {
      Task { await model.toggle(todo.id) }
    }
    .overlay(alignment: .bottom) {
      if !isLast { Hairline(leadingInset: Self.hairlineInset) }
    }
    if selection == nil {
      // 보이는 글자 오른쪽의 기본 화살표(›)가 디자인과 맞지 않아 투명한 링크를 행 뒤에 깐다. 행 전체를 누르면 상세로 간다.
      // 눌러서 상세가 열린다는 것을 알리려고 행에 버튼 특성을 더한다(체크 토글은 따로 남는다).
      content
        .accessibilityAddTraits(.isButton)
        .background { NavigationLink(value: todo.id) { EmptyView() }.opacity(0) }
    } else {
      content.tag(todo.id)
    }
  }

  private var emptyState: some View {
    ContentUnavailableView {
      Label {
        Text("할 일이 없어요")
          .font(DesignTokens.Typography.heading)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
      } icon: {
        Image(systemName: "checklist")
          .foregroundStyle(DesignTokens.Palette.textMuted)
      }
    }
  }

  /// 머리글이 있을 때의 빈 화면 안내: 머리글(달력) 바로 아래의 낮은 한 줄.
  /// 큰 안내(`emptyState`)를 줄로 넣으면 키가 커서 SE에서는 아래 입력창 뒤로 잘리므로, 아이콘과 글자를 가로로 놓아 낮게 한다.
  private var emptyRow: some View {
    Label {
      Text("할 일이 없어요")
        .font(DesignTokens.Typography.heading)
        .foregroundStyle(DesignTokens.Palette.textSecondary)
    } icon: {
      Image(systemName: "checklist")
        .foregroundStyle(DesignTokens.Palette.textMuted)
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, DesignTokens.Space.xl)
  }

  private var isEmpty: Bool {
    model.snapshot.date == model.date && model.snapshot.groups.isEmpty && model.snapshot.candidates.isEmpty
  }

  /// 순서 편집 중인지(iOS의 편집 모드). 맥에는 편집 모드가 없다.
  private var isReordering: Bool {
    #if os(iOS)
      editMode.isEditing
    #else
      false
    #endif
  }
}

/// 섹션 머리글 틀. `.plain` 목록에서는 머리글이 위에 고정되는데 바탕이 투명하면 아래로 지나가는 행의 체크박스·제목과
/// 스와이프로 드러난 버튼이 글자 뒤로 비쳐 겹친다. 목록 바탕과 같은 색으로 줄 전체를 채워 아래 행을 가린다.
private struct PinnedSectionHeader<Content: View>: View {
  private let content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  var body: some View {
    content
      // 높이는 44 이상이다: 머리글 오른쪽의 + 버튼이 44 터치 영역을 갖고, "루틴 후보" 머리글도 같은 높이로 맞춘다.
      .frame(maxWidth: .infinity, minHeight: DesignTokens.Size.hitTarget, alignment: .leading)
      // 머리글 내용 영역은 목록 좌우 여백 안쪽이라 그대로 칠하면 양옆이 비친다. 여백(최대 24) 밖까지 번지게 칠한다.
      // 글자 위쪽에도 머리글 여백이 있어 고정됐을 때 그 띠로 아래 행이 비친다. 위로도 번지게 칠한다.
      .background {
        DesignTokens.Palette.canvas
          .padding(.horizontal, -DesignTokens.Space.xl)
          .padding(.top, -DesignTokens.Space.md)
      }
  }
}
