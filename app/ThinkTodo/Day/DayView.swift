import SwiftUI
import ThinkTodoCore

/// 하루 화면: 날짜 이동, 카테고리별 할 일, 루틴 후보, 아래의 추가 입력.
struct DayView: View {
  @Bindable var model: DayViewModel
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack {
      List {
        ForEach(model.snapshot.groups, id: \.category?.id) { group in
          Section {
            ForEach(group.todos) { todo in
              NavigationLink(value: todo.id) {
                TodoRow(todo: todo) { Task { await model.toggle(todo.id) } }
              }
              .contextMenu {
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
      .toolbar {
        ToolbarItem(placement: .navigation) {
          Button { Task { await model.moveDay(by: -1) } } label: { Image(systemName: "chevron.left") }
            .accessibilityLabel("전날")
        }
        ToolbarItemGroup(placement: .primaryAction) {
          Button("오늘") { Task { await model.goToToday() } }
          Button { Task { await model.moveDay(by: 1) } } label: { Image(systemName: "chevron.right") }
            .accessibilityLabel("다음날")
          #if os(iOS)
            // 목록 순서를 바꾸는 손잡이는 편집 모드에서만 나온다.
            EditButton()
          #endif
        }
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

  /// 앱은 한국어만 쓰므로 로캘을 고정한다(시스템 언어와 관계없이 "12월 1일 화요일" 꼴).
  private var title: String {
    let date = model.date
    guard
      let converted = Calendar(identifier: .gregorian).date(
        from: DateComponents(year: date.year, month: date.month, day: date.day))
    else { return date.string }
    return converted.formatted(
      .dateTime.month().day().weekday(.wide).locale(Locale(identifier: "ko_KR")))
  }
}
