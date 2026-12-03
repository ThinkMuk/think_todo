#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 오늘 칸(고른 날): 머리(제목, 부제, 날 이동 `‹ 오늘 ›`, 다른 날이면 `‹ 오늘로 ›`), 입력 줄, 목록.
  /// 목록은 밀린 일(고른 날이 오늘일 때만), 카테고리별 할 일, 루틴 후보 순이다.
  /// 행을 누르면 `selection`이 그 행으로 옮겨 가고 할 일 상세 시트가 열린다(시트가 떠 있으면 `MacRoot`가 막는다). 목록 선택(`List(selection:)`)은 쓰지 않는다.
  struct PickedDayColumn: View {
    let screens: AppScreens
    let filter: CategoryFilter
    @Binding var selection: MacSelection?

    @State private var text = ""
    /// 입력 줄 칩에서 고른 카테고리(nil이면 미분류). 사이드바 거르기가 카테고리를 고르면 그것을 따른다.
    @State private var chip = ChipChoice()
    @FocusState private var isFocused: Bool

    private var model: DayViewModel { screens.picked }
    private var today: CalendarDate { screens.todayDate }

    /// 줄 사이 구분선의 왼쪽 들여쓰기: 체크 칸 폭과 그 오른쪽 간격(`TodayBriefingList`와 같다).
    private static var hairlineInset: CGFloat { DesignTokens.Size.hitTarget + DesignTokens.Space.sm }

    /// 행 좌우 안쪽 여백 16(선택 면이 좌우로 8 더 나오므로 부모 여백은 8 이상이어야 한다).
    private static var rowInsets: EdgeInsets {
      EdgeInsets(top: 0, leading: DesignTokens.Space.md, bottom: 0, trailing: DesignTokens.Space.md)
    }

    var body: some View {
      VStack(alignment: .leading, spacing: 0) {
        head
        input
        list
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .onChange(of: filter, initial: true) { _, next in chip.filterChanged(to: next) }
    }

    // MARK: 머리

    /// 왼쪽에 제목과 부제, 오른쪽에 `‹ 오늘 ›`. 좁아지면 글이 줄고 단추는 그대로 둔다.
    private var head: some View {
      let counts = filter.counts(in: model.shown)
      let date = model.date
      // 읽는 중에는 개수를 말하지 않는다(0개로 읽혀 "할 일 없음"이 잠깐 보이지 않게).
      let subtitle =
        model.isSettled
        ? TodayColumnText.subtitle(date: date, today: today, done: counts.done, total: counts.total)
        : TodayColumnText.loadingSubtitle(date: date, today: today)
      return HStack(alignment: .center, spacing: DesignTokens.Space.sm) {
        MacColumnTitle(
          title: TodayColumnText.title(date: date, today: today),
          subtitle: subtitle,
          titleFont: DesignTokens.Typography.title
        )
        Spacer(minLength: 0)
        dayControl(date: date)
          .layoutPriority(1)
      }
      .padding(.horizontal, DesignTokens.Space.md)
      .padding(.top, DesignTokens.Space.md)
      .padding(.bottom, DesignTokens.Space.sm)
    }

    /// 하루 앞뒤로 옮기는 `‹` `›`와 오늘로 돌아오는 단추(오늘을 보는 중이면 "오늘"이고 눌리지 않는다, 다른 날이면 "오늘로").
    private func dayControl(date: CalendarDate) -> some View {
      HStack(spacing: DesignTokens.Space.xxs) {
        IconButton(systemName: "chevron.left", accessibilityLabel: "이전 날") { move(by: -1) }
        Button(TodayColumnText.returnButtonTitle(date: date, today: today)) { pick(today) }
          .buttonStyle(.app(.secondary, size: .compact))
          .disabled(date == today)
          .accessibilityLabel("오늘로")
        IconButton(systemName: "chevron.right", accessibilityLabel: "다음 날") { move(by: 1) }
      }
      .fixedSize()
    }

    /// 고른 날을 하루씩 옮긴다. 앞 날의 상세는 `MacRoot`가 고른 날이 바뀐 것을 보고 닫는다.
    private func move(by days: Int) {
      pick(model.date.adding(days: days))
    }

    private func pick(_ date: CalendarDate) {
      Task { await screens.pick(date) }
    }

    // MARK: 입력 줄

    private var input: some View {
      QuickAddField(text: $text, focus: $isFocused, onSubmit: submit) {
        CategoryChip(categories: model.categories, selection: chipBinding)
      }
      .padding(Self.inputInsets)
    }

    /// 입력 줄 바깥 여백: 가로 16, 위 4, 아래 12.
    static var inputInsets: EdgeInsets {
      EdgeInsets(
        top: DesignTokens.Space.xxs, leading: DesignTokens.Space.md, bottom: DesignTokens.Space.sm,
        trailing: DesignTokens.Space.md)
    }

    /// 칩에서 고른 것만 "직접 고른 값"으로 센다. 거르기가 바꾼 값은 `onChange`가 따로 넣는다.
    /// 고르고 나면 포커스가 글 입력 칸으로 돌아온다(같은 항목을 다시 골라도 단추 동작은 불린다).
    private var chipBinding: Binding<UUID?> {
      Binding(
        get: { chip.selection },
        set: {
          chip.userPicked($0)
          isFocused = true
        })
    }

    /// 카테고리 머리글의 +: 위 입력 줄의 칩을 그 카테고리로 바꾸고 입력 칸에 포커스를 준다(직접 고른 값으로 센다).
    /// 맥은 입력 줄이 늘 칸 위에 떠 있어, iOS처럼 섹션 안에 줄을 새로 열지 않는다.
    private func startAdding(in categoryId: UUID?) {
      chip.userPicked(categoryId)
      isFocused = true
    }

    private func submit() {
      let title = text
      // 지워진 카테고리를 고른 채로 두었으면 미분류로 넣는다(없는 id로 할 일을 만들지 않는다).
      let target = AddCategory.resolved(chip.selection, in: model.categories)
      Task {
        // 저장하는 사이 덧붙여 적은 글은 지우지 않는다(빠른 메모와 같은 규칙).
        if await model.addTodo(title: title, categoryId: target) {
          text = QuickMemoDraft.textAfterSuccessfulSave(saved: title, current: text)
        }
        // 이어서 바로 다음 할 일을 적을 수 있게 한다.
        isFocused = true
      }
    }

    // MARK: 목록

    /// 밀린 일은 실제 오늘의 것이라, 고른 날이 오늘일 때만 이 칸에 그린다.
    private var overdue: [TodayBriefing.Row] {
      model.date == today ? screens.today.briefing.overdue : []
    }

    /// 할 일이 없는 카테고리도 머리글과 +를 보인다(맥은 칸이 넓다). 규칙은 `CategoryFilter.sections`가 정한다.
    private var groups: [CategoryFilter.Section] {
      filter.sections(of: model.shown.groups, categories: model.categories)
    }

    /// 섹션 머리글의 왼쪽 들여쓰기. 색 점이 칸 왼쪽 끝에 붙어 보이지 않게 한다.
    private static var headerInset: CGFloat { DesignTokens.Space.xs }

    /// 루틴 후보는 할 일과 같이 거른다.
    private var candidates: [Routine] {
      filter.apply(to: model.shown.candidates, categories: model.categories)
    }

    private var list: some View {
      List {
        if !overdue.isEmpty { overdueSection }
        ForEach(groups, id: \.category?.id) { group in
          Section {
            ForEach(group.todos) { todo in
              row(todo, colorHex: group.category?.color, isLast: todo.id == group.todos.last?.id)
            }
            .onMove { source, destination in
              Task { await model.moveTodos(categoryId: group.category?.id, from: source, to: destination) }
            }
          } header: {
            MacSectionHeader {
              // + 버튼은 머리글 묶음(`CategorySectionHeader`의 접근성 요소) 밖, 그 옆에 둔다(`DayListView`와 같다).
              HStack(spacing: 0) {
                CategorySectionHeader(
                  name: group.category?.name, colorHex: group.category?.color,
                  done: group.todos.filter(\.isDone).count, total: group.todos.count,
                  background: DesignTokens.Palette.Hex.surface)
                SectionAddButton(categoryName: group.category?.name) { startAdding(in: group.category?.id) }
              }
              .padding(.leading, Self.headerInset)
            }
            .listRowInsets(Self.rowInsets)
          }
        }
        if !candidates.isEmpty { candidateSection }
        if isEmpty { emptyRow }
      }
      .listStyle(.plain)
      .scrollContentBackground(.hidden)
    }

    /// 날짜를 막 바꾸어 아직 읽는 중일 때(`isSettled`가 false)는 빈 안내를 띄우지 않는다.
    private var isEmpty: Bool {
      model.isSettled && groups.isEmpty && overdue.isEmpty && candidates.isEmpty
    }

    private var emptyRow: some View {
      Text(filter == .all ? "할 일이 없어요. 위에 적어 보세요." : "이 카테고리에는 할 일이 없어요.")
        .font(DesignTokens.Typography.body)
        .foregroundStyle(DesignTokens.Palette.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, DesignTokens.Space.sm)
        .listRowInsets(Self.rowInsets)
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private var overdueSection: some View {
      Section {
        ForEach(overdue) { item in
          MacOverdueRow(
            model: screens.today, item: item, today: today, selection: $selection,
            isLast: item.id == overdue.last?.id
          )
          .listRowInsets(Self.rowInsets)
          .listRowSeparator(.hidden)
          .listRowBackground(Color.clear)
        }
      } header: {
        MacSectionHeader {
          HStack(spacing: DesignTokens.Space.xs) {
            Text("밀린 일")
              .font(DesignTokens.Typography.label)
              .foregroundStyle(DesignTokens.Palette.highlight)
            Text("\(overdue.count)")
              .font(DesignTokens.Typography.caption)
              .monospacedDigit()
              .foregroundStyle(DesignTokens.Palette.highlight)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("밀린 일, \(overdue.count)개")
          .accessibilityAddTraits(.isHeader)
          .padding(.leading, Self.headerInset)
        }
        .listRowInsets(Self.rowInsets)
      }
    }

    private var candidateSection: some View {
      Section {
        ForEach(candidates) { routine in
          CandidateRow(
            routine: routine,
            onAccept: { Task { await model.accept(routine) } },
            onSkip: { Task { await model.skip(routine) } }
          )
          .listRowInsets(Self.rowInsets)
          .listRowSeparator(.hidden)
          .listRowBackground(Color.clear)
        }
      } header: {
        // 후보는 완료 개념이 없어 개수는 보이지 않는다(`DayListView`와 같다).
        MacSectionHeader {
          CategorySectionHeader(
            name: "루틴 후보", colorHex: nil, done: 0, total: 0, background: DesignTokens.Palette.Hex.surface)
          .padding(.leading, Self.headerInset)
        }
        .listRowInsets(Self.rowInsets)
      }
    }

    private func row(_ todo: Todo, colorHex: String?, isLast: Bool) -> some View {
      let target = MacSelection(id: todo.id, origin: .day(model.date))
      return TodoRow(todo: todo, colorHex: colorHex, isSelected: selection == target) {
        Task { await model.toggle(todo.id) }
      }
      .overlay(alignment: .bottom) {
        if !isLast { Hairline(leadingInset: Self.hairlineInset) }
      }
      .contentShape(Rectangle())
      .onTapGesture { $selection.toggle(target) }
      .macDetailAction(selection: $selection, target: target, label: todo.title)
      .macTodoMenu(model: model, todo: todo, today: today)
      .listRowInsets(Self.rowInsets)
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
    }
  }
#endif
