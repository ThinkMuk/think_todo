#if os(macOS)
  import SwiftUI
  import ThinkTodoCore

  /// 보드의 여러 칸이 같이 쓰는 글자 모양.
  enum MacText {
    /// "12월 1일 화요일".
    static func fullDay(_ date: CalendarDate) -> String {
      date.koreanText(.dateTime.month().day().weekday(.wide))
    }

    /// "11월 30일".
    static func monthDay(_ date: CalendarDate) -> String {
      date.koreanText(.dateTime.month().day())
    }

    /// "일요일".
    static func weekday(_ date: CalendarDate) -> String {
      date.koreanText(.dateTime.weekday(.wide))
    }

    /// 공백뿐인 메모는 메모 없음으로 본다(`DayViewModel`이 저장할 때와 같은 기준).
    static func hasMemo(_ todo: Todo) -> Bool {
      todo.memo?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    /// 머리 아래 줄: "일요일 · 3 / 5". 할 일이 없으면 앞부분만 쓴다.
    static func subtitle(_ lead: String, done: Int, total: Int) -> String {
      total > 0 ? "\(lead) · \(done) / \(total)" : lead
    }
  }

  extension Binding where Value == MacSelection? {
    /// 같은 행을 다시 누르면 상세를 닫고, 다른 행을 누르면 그 행으로 옮긴다.
    func toggle(_ next: MacSelection) {
      wrappedValue = wrappedValue == next ? nil : next
    }
  }

  extension View {
    /// 보드의 칸 상자: 면(surface), 선(line) 테두리, 둥근 모서리(`Radius.control`). 안의 목록이 모서리 밖으로 번지지 않게 먼저 자르고 그 위에 테두리를 얹는다.
    func macBox() -> some View {
      let shape = RoundedRectangle(cornerRadius: DesignTokens.Radius.control)
      return
        background(DesignTokens.Palette.surface, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(DesignTokens.Palette.line, lineWidth: 1) }
    }

    /// 행을 누르는 것과 같은 일(상세 열고 닫기)을 보조기술에도 준다. 행 안의 체크 버튼과는 다른 동작이다.
    /// `onTapGesture`는 보조기술의 누르기(AXPress)로 이어지지 않아, 이름 없는 기본 동작을 따로 단다. 이름 있는 동작은 동작 목록에서 읽히는 말이다.
    /// 행을 한 묶음으로 세워 그 묶음에만 동작과 버튼 특성을 단다. 묶지 않으면 동작이 안의 체크 버튼에도 번져 체크가 상세 열기로 바뀌고,
    /// 버튼 특성은 누를 수 없는 안쪽 글자마다 붙는다.
    func macDetailAction(selection: Binding<MacSelection?>, target: MacSelection, label: String) -> some View {
      accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { selection.toggle(target) }
        .accessibilityAction(named: selection.wrappedValue == target ? "상세 닫기" : "상세 열기") {
          selection.toggle(target)
        }
    }

    /// 행의 오른쪽 클릭 메뉴: 미루기(첫 빠른 미루기), 삭제. `TodayBriefingList`의 행 메뉴와 같은 두 가지다.
    func macTodoMenu(model: DayViewModel, todo: Todo, today: CalendarDate) -> some View {
      // 지난 날짜면 오늘로, 아니면 그 날짜의 다음 날로 미룬다.
      let postpone = PostponePlan.make(todoDate: todo.date, today: today).quick[0]
      return contextMenu {
        Button {
          Task { await model.postpone(todo.id, to: postpone.date) }
        } label: {
          Label(postpone.action.title, systemImage: postpone.action.symbolName)
        }
        Button(role: .destructive) {
          Task { await model.delete(todo.id) }
        } label: {
          Label(AppAction.delete.title, systemImage: AppAction.delete.symbolName)
        }
      }
    }
  }

  /// 밀린 일 행(오늘 칸의 밀린 일 묶음이 쓴다). 체크는 오늘 모델로 토글하고, 누르면 `.overdue` 선택으로 상세가 열린다.
  /// 목록 행이든 카드 안이든 쓸 수 있게 행 틀(좌우 여백, 배경)은 부르는 쪽이 정한다.
  struct MacOverdueRow: View {
    let model: DayViewModel
    let item: TodayBriefing.Row
    let today: CalendarDate
    @Binding var selection: MacSelection?
    let isLast: Bool

    var body: some View {
      let todo = item.todo
      let target = MacSelection(id: todo.id, origin: .overdue)
      BriefingRow(
        title: todo.title, isDone: todo.isDone, hasMemo: MacText.hasMemo(todo), colorHex: item.category?.color,
        detail: BriefingRowDetail(date: item.isPast ? todo.date : nil, categoryName: item.category?.name),
        isSelected: selection == target
      ) {
        Task { await model.toggle(todo.id) }
      }
      .overlay(alignment: .bottom) {
        if !isLast { Hairline(leadingInset: DesignTokens.Size.hitTarget + DesignTokens.Space.sm) }
      }
      .contentShape(Rectangle())
      .onTapGesture { $selection.toggle(target) }
      .macDetailAction(selection: $selection, target: target, label: todo.title)
      .macTodoMenu(model: model, todo: todo, today: today)
    }
  }

  /// 칸 안의 묶음 머리글. 목록 머리글은 스크롤하면 위에 고정되어 아래 행이 비치므로 면(surface)으로 가린다.
  /// 행 좌우 여백(16) 밖까지 번지게 칠해 양옆이 비치지 않게 한다.
  struct MacSectionHeader<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
      self.content = content()
    }

    var body: some View {
      content
        .padding(.vertical, DesignTokens.Space.xs)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
          DesignTokens.Palette.surface
            .padding(.horizontal, -DesignTokens.Space.xl)
            .padding(.top, -DesignTokens.Space.md)
        }
    }
  }

  /// 칸 머리 한 줄의 글자 두 줄(제목과 그 아래 보조 글).
  struct MacColumnTitle: View {
    let title: String
    let subtitle: String
    let titleFont: Font

    var body: some View {
      VStack(alignment: .leading, spacing: DesignTokens.Space.xxs) {
        Text(title)
          .font(titleFont)
          .foregroundStyle(DesignTokens.Palette.textPrimary)
          .lineLimit(1)
          .accessibilityAddTraits(.isHeader)
        Text(subtitle)
          .font(DesignTokens.Typography.caption)
          .foregroundStyle(DesignTokens.Palette.textSecondary)
          .lineLimit(1)
      }
    }
  }
#endif
