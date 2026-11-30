import SwiftUI
import ThinkTodoCore

/// 하루 화면에서 갈 수 있는 곳(할 일 상세는 `UUID`로 간다).
private enum DayRoute: Hashable {
  case calendar
  case categories
  case routines
  case settings
}

/// 하루 화면: 날짜 이동, 카테고리별 할 일, 루틴 후보, 아래의 추가 입력. 툴바로 달력과 관리 화면에 간다.
struct DayView: View {
  @Bindable var model: DayViewModel
  let month: MonthViewModel
  let manage: ManageViewModel
  let settings: SettingsViewModel
  @Environment(\.scenePhase) private var scenePhase

  @State private var path = NavigationPath()
  #if os(iOS)
    @State private var editMode = EditMode.inactive
  #endif

  var body: some View {
    NavigationStack(path: $path) {
      List {
        ForEach(model.snapshot.groups, id: \.category?.id) { group in
          Section {
            ForEach(group.todos) { todo in
              NavigationLink(value: todo.id) {
                TodoRow(todo: todo) { Task { await model.toggle(todo.id) } }
              }
              .swipeActions(edge: .leading) {
                Button("내일로") { Task { await model.postpone(todo.id, to: todo.date.adding(days: 1)) } }
                  .tint(DesignTokens.accent)
              }
              .contextMenu {
                Button("내일로") { Task { await model.postpone(todo.id, to: todo.date.adding(days: 1)) } }
                Button("삭제", role: .destructive) { Task { await model.delete(todo.id) } }
              }
              .listRowBackground(DesignTokens.background)
            }
            .onDelete { offsets in
              let ids = offsets.map { group.todos[$0].id }
              Task { for id in ids { await model.delete(id) } }
            }
            .onMove { source, destination in
              Task { await model.moveTodos(categoryId: group.category?.id, from: source, to: destination) }
            }
          } header: {
            Text(group.category?.name ?? "미분류")
          }
        }

        if !model.snapshot.candidates.isEmpty {
          Section("루틴 후보") {
            ForEach(model.snapshot.candidates) { routine in
              CandidateRow(
                routine: routine,
                onAccept: { Task { await model.accept(routine) } },
                onSkip: { Task { await model.skip(routine) } }
              )
              .listRowBackground(DesignTokens.background)
            }
          }
        }
      }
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
      .navigationTitle(title)
      #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
      #endif
      .navigationDestination(for: UUID.self) { id in
        if let todo = model.todo(id: id) {
          TodoDetailView(model: model, todo: todo)
        }
      }
      .navigationDestination(for: DayRoute.self) { route in
        switch route {
        case .calendar:
          // 날짜를 누르면 이 화면이 그 날로 바뀐다(달력은 스스로 닫힌다).
          MonthView(model: month) { date in Task { await model.select(date) } }
        case .categories:
          CategoryListView(model: manage)
        case .routines:
          RoutineListView(model: manage)
        case .settings:
          SettingsView(model: settings)
        }
      }
      .toolbar {
        ToolbarItemGroup(placement: .navigation) {
          Button { Task { await model.moveDay(by: -1) } } label: { Image(systemName: "chevron.left") }
            .accessibilityLabel("전날")
        }
        ToolbarItemGroup(placement: .primaryAction) {
          Button("오늘") { Task { await model.goToToday() } }
          Button { Task { await model.moveDay(by: 1) } } label: { Image(systemName: "chevron.right") }
            .accessibilityLabel("다음날")
          Menu {
            #if os(iOS)
              // 목록 순서를 바꾸는 손잡이는 편집 모드에서만 나온다. 툴바가 좁아(날짜 제목이 잘린다) 버튼 대신 메뉴에 둔다.
              Button(
                editMode.isEditing ? "순서 바꾸기 끝내기" : "순서 바꾸기", systemImage: "arrow.up.arrow.down"
              ) { editMode = editMode.isEditing ? .inactive : .active }
            #endif
            Button("달력", systemImage: "calendar") {
              month.show(model.date)
              path.append(DayRoute.calendar)
            }
            Button("카테고리", systemImage: "folder") { path.append(DayRoute.categories) }
            Button("루틴", systemImage: "repeat") { path.append(DayRoute.routines) }
            Button("설정", systemImage: "gearshape") { path.append(DayRoute.settings) }
          } label: {
            Image(systemName: "ellipsis.circle")
          }
          .accessibilityLabel("더보기")
        }
      }
      // 다른 화면에서 돌아오면 카테고리·루틴이 바뀌었을 수 있으므로 다시 읽는다.
      .onChange(of: path.count) { old, new in
        if new < old { Task { await model.load() } }
      }
    }
    .task { await model.load() }
    .onChange(of: scenePhase) { _, phase in
      // 다른 기기의 동기화나 날짜 변경을 반영하려고 앞으로 돌아올 때 다시 읽는다.
      if phase == .active { Task { await model.load() } }
    }
    .alert(
      "확인해 주세요",
      isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
    ) {
      Button("확인", role: .cancel) {}
    } message: {
      Text(model.errorMessage ?? "")
    }
  }

  private var isEmpty: Bool {
    model.snapshot.date == model.date && model.snapshot.groups.isEmpty && model.snapshot.candidates.isEmpty
  }

  /// "12월 1일 화요일" 꼴.
  private var title: String {
    model.date.koreanText(.dateTime.month().day().weekday(.wide))
  }
}
