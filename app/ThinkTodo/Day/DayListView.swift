import SwiftUI
import ThinkTodoCore

/// 하루 목록: 카테고리별 할 일, 루틴 후보, 아래의 추가 입력. 오늘 화면, 달력의 고른 날, 맥의 가운데 칸이 같이 쓴다.
/// 내비게이션 컨테이너와 날짜 이동은 쓰는 쪽이 준다(읽기도 `AppScreens`가 한다).
///
/// 행을 누르면: 선택 바인딩이 없으면 `NavigationLink(value: todo.id)`(쓰는 쪽이 `navigationDestination(for: UUID.self)`를 건다),
/// 있으면 `selection`에 id가 들어간다(`List(selection:)`, 맥의 오른쪽 상세 칸).
struct DayListView<Footer: View>: View {
  let model: DayViewModel
  private let selection: Binding<UUID?>?
  /// 선택 바인딩이 있을 때 지금 고른 행. 바인딩을 본문에서 읽지 않고 만들 때 한 번 읽어 둔다
  /// (쓰는 쪽이 고르는 값이 바뀔 때마다 이 뷰를 다시 만들어 주므로, 표시가 늘 새 값을 따른다).
  private let selectedID: UUID?
  private let footer: Footer
  #if os(iOS)
    @State private var editMode = EditMode.inactive
  #endif

  /// `footer`는 목록의 마지막 줄로 그린다(구분선·배경 없음).
  init(model: DayViewModel, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
    self.model = model
    selection = nil
    selectedID = nil
    self.footer = footer()
  }

  init(model: DayViewModel, selection: Binding<UUID?>, @ViewBuilder footer: () -> Footer = { EmptyView() }) {
    self.model = model
    self.selection = selection
    selectedID = selection.wrappedValue
    self.footer = footer()
  }

  var body: some View {
    list
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
      #if os(iOS)
        .environment(\.editMode, $editMode)
      #endif
      .overlay {
        // 날짜를 막 바꾸어 아직 읽는 중일 때(스냅샷 날짜가 다를 때)는 빈 화면 안내를 띄우지 않는다.
        if isEmpty {
          ContentUnavailableView("할 일 없음", systemImage: "checklist")
        }
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        AddTodoField { title in await model.addTodo(title: title, categoryId: nil) }
      }
      // 스택 바깥에 칠하면 스택 루트의 시스템 배경이 가린다. 내용을 창 전체로 늘리고 안전 영역까지 칠한다.
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background { DesignTokens.background.ignoresSafeArea() }
      #if os(iOS)
        .toolbar {
          // 목록 순서를 바꾸는 손잡이는 편집 모드에서만 나온다.
          ToolbarItem(placement: .primaryAction) {
            Button(editMode.isEditing ? "순서 바꾸기 끝내기" : "순서 바꾸기") {
              editMode = editMode.isEditing ? .inactive : .active
            }
          }
        }
      #endif
      .alert(
        "확인해 주세요",
        isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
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
    ForEach(model.snapshot.groups, id: \.category?.id) { group in
      Section {
        ForEach(group.todos) { todo in
          row(todo)
            .swipeActions(edge: .leading) {
              Button("내일로") { Task { await model.postpone(todo.id, to: todo.date.adding(days: 1)) } }
                .tint(DesignTokens.accent)
            }
            .contextMenu {
              Button("내일로") { Task { await model.postpone(todo.id, to: todo.date.adding(days: 1)) } }
              Button("삭제", role: .destructive) { Task { await model.delete(todo.id) } }
            }
            .listRowBackground(rowBackground(for: todo.id))
        }
        .onDelete { offsets in
          let ids = offsets.map { group.todos[$0].id }
          Task { for id in ids { await model.delete(id) } }
        }
        .onMove { source, destination in
          Task { await model.moveTodos(categoryId: group.category?.id, from: source, to: destination) }
        }
      } header: {
        PinnedSectionHeader(title: group.category?.name ?? "미분류")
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
          .listRowBackground(DesignTokens.background)
          // 후보 행도 `Routine.id`로 자동 태그되어 선택될 수 있다. 선택되면 상세 칸이 낯선 id를 받으므로 막는다.
          .selectionDisabled()
        }
      } header: {
        PinnedSectionHeader(title: "루틴 후보")
      }
    }

    footer
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
      .selectionDisabled()
  }

  /// 행 바탕. `listRowBackground`가 맥의 선택 강조를 덮을 수 있어, 선택 목록에서는 고른 행을 옅은 바탕으로 따로 보인다
  /// (`MonthView`의 고른 날 표시와 같은 값). 선택 바인딩이 없으면 늘 바탕색이다.
  @ViewBuilder
  private func rowBackground(for id: UUID) -> some View {
    if selectedID == id {
      DesignTokens.background.overlay(DesignTokens.ringTrack)
    } else {
      DesignTokens.background
    }
  }

  @ViewBuilder
  private func row(_ todo: Todo) -> some View {
    let content = TodoRow(todo: todo) { Task { await model.toggle(todo.id) } }
    if selection == nil {
      NavigationLink(value: todo.id) { content }
    } else {
      content.tag(todo.id)
    }
  }

  private var isEmpty: Bool {
    model.snapshot.date == model.date && model.snapshot.groups.isEmpty && model.snapshot.candidates.isEmpty
  }
}

/// 섹션 머리글. `.plain` 목록에서는 머리글이 위에 고정되는데 바탕이 투명하면 아래로 지나가는 행의 체크박스·제목과
/// 스와이프로 드러난 버튼이 글자 뒤로 비쳐 겹친다. 목록 바탕과 같은 색으로 줄 전체를 채워 아래 행을 가린다.
private struct PinnedSectionHeader: View {
  let title: String

  var body: some View {
    Text(title)
      .frame(maxWidth: .infinity, alignment: .leading)
      // 머리글 내용 영역은 목록 좌우 여백 안쪽이라 그대로 칠하면 양옆이 비친다. 여백(최대 24) 밖까지 번지게 칠한다.
      // 글자 위쪽에도 머리글 여백(약 14)이 있어 고정됐을 때 그 띠로 아래 행이 비친다. 위로도 번지게 칠한다.
      .background {
        DesignTokens.background
          .padding(.horizontal, -DesignTokens.Spacing.large)
          .padding(.top, -DesignTokens.Spacing.medium)
      }
  }
}
