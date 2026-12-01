#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 가운데의 고른 날 칸: 머리(제목과 `완료 / 전체`), 입력 줄, 목록.
  /// 목록은 밀린 일(고른 날이 오늘이고 넓은 창이 아닐 때), 카테고리별 할 일, 루틴 후보(넓은 창이 아닐 때) 순이다.
  /// 행을 누르면 `selection`이 그 행으로 옮겨 가고(같은 행을 다시 누르면 닫힘) 오른쪽 상세 칸이 열린다. 목록 선택(`List(selection:)`)은 쓰지 않는다.
  struct PickedDayColumn: View {
    let screens: AppScreens
    let layout: MacLayout
    let filter: CategoryFilter
    @Binding var selection: MacSelection?
    /// 올라갈 때마다 입력 줄이 포커스를 받는다(옆 날 칸의 `+`가 올린다. ⌘N은 빠른 메모가 따로 연다).
    let focusToken: Int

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
      .onChange(of: focusToken) { _, _ in isFocused = true }
    }

    // MARK: 머리

    private var head: some View {
      let counts = filter.counts(in: model.snapshot)
      let date = model.date
      return MacColumnTitle(
        title: date == today ? "오늘" : MacText.monthDay(date),
        subtitle: MacText.subtitle(MacText.fullDay(date), done: counts.done, total: counts.total),
        titleFont: DesignTokens.Typography.title
      )
      .padding(.horizontal, DesignTokens.Space.md)
      .padding(.top, DesignTokens.Space.md)
      .padding(.bottom, DesignTokens.Space.sm)
    }

    // MARK: 입력 줄

    private var input: some View {
      QuickAddField(text: $text, focus: $isFocused, onSubmit: submit) {
        CategoryChip(categories: model.categories, selection: chipBinding)
      }
      .padding(.horizontal, DesignTokens.Space.md)
      .padding(.bottom, DesignTokens.Space.xs)
    }

    /// 칩에서 고른 것만 "직접 고른 값"으로 센다. 거르기가 바꾼 값은 `onChange`가 따로 넣는다.
    private var chipBinding: Binding<UUID?> {
      Binding(get: { chip.selection }, set: { chip.userPicked($0) })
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

    /// 밀린 일은 실제 오늘의 것이라, 고른 날이 오늘일 때만 이 칸에 그린다(넓은 창은 곁 칸이 맡는다).
    private var overdue: [TodayBriefing.Row] {
      layout.showsOverdueInPicked && model.date == today ? screens.today.briefing.overdue : []
    }

    private var groups: [DaySnapshot.Group] {
      filter.apply(to: model.snapshot.groups)
    }

    /// 날짜 칸의 후보는 할 일과 같이 거른다. 곁 칸의 후보 카드는 설계 6.4가 말하지 않아 아직 거르지 않는다.
    private var candidates: [Routine] {
      guard layout.showsCandidatesInPicked else { return [] }
      return filter.apply(to: model.snapshot.candidates, categories: model.categories)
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
              CategorySectionHeader(
                name: group.category?.name, colorHex: group.category?.color,
                done: group.todos.filter(\.isDone).count, total: group.todos.count,
                background: DesignTokens.Palette.Hex.surface)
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

    /// 날짜를 막 바꾸어 아직 읽는 중일 때(스냅샷 날짜가 다를 때)는 빈 안내를 띄우지 않는다.
    private var isEmpty: Bool {
      model.snapshot.date == model.date && groups.isEmpty && overdue.isEmpty && candidates.isEmpty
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
      .accessibilityAddTraits(.isButton)
      .macDetailAction(selection: $selection, target: target)
      .macTodoMenu(model: model, todo: todo, today: today)
      .listRowInsets(Self.rowInsets)
      .listRowSeparator(.hidden)
      .listRowBackground(Color.clear)
    }
  }
#endif
