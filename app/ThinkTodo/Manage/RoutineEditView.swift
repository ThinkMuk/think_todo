import SwiftUI
import ThinkTodoCore

/// 루틴을 고친다: 제목, 메모, 카테고리, 요일(기본 매일), 시작일(기본 오늘), 켜기/끄기. 시트 안에서 열리고, 저장하면 닫힌다.
/// 제목·요일 같은 입력 규칙은 코어가 검사하고, 거절하면 알림만 뜨고 시트는 열려 있다.
struct RoutineEditView: View {
  let model: ManageViewModel
  @State private var draft: Routine
  @State private var memo: String
  @Environment(\.dismiss) private var dismiss

  init(model: ManageViewModel, routine: Routine) {
    self.model = model
    _draft = State(initialValue: routine)
    _memo = State(initialValue: routine.memo ?? "")
  }

  private var isNew: Bool { !model.routines.contains { $0.id == draft.id } }

  var body: some View {
    Form {
      Section("제목") {
        TextField("제목", text: $draft.title)
      }
      Section("메모") {
        TextField("메모", text: $memo, axis: .vertical)
          .lineLimit(1...4)
      }
      Section("카테고리") {
        Picker("카테고리", selection: categorySelection) {
          Text("미분류").tag(UUID?.none)
          ForEach(model.categories) { category in
            Text(category.name).tag(UUID?.some(category.id))
          }
        }
      }
      Section("요일") {
        HStack(spacing: DesignTokens.Spacing.small) {
          ForEach(Array(RoutineListView.weekdayNames.enumerated()), id: \.offset) { index, name in
            let weekday = index + 1
            let isOn = draft.weekdays.contains(weekday)
            Button { toggle(weekday) } label: {
              Text(name)
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(isOn ? DesignTokens.accent : Color.clear, in: Capsule())
                .foregroundStyle(isOn ? DesignTokens.background : Color.primary)
                .overlay { Capsule().stroke(Color.secondary.opacity(0.4), lineWidth: isOn ? 0 : 1) }
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(name)요일")
            .accessibilityAddTraits(isOn ? .isSelected : [])
          }
        }
      }
      Section {
        DatePicker("시작일", selection: startDate, displayedComponents: .date)
          .environment(\.locale, Locale(identifier: "ko_KR"))
        Toggle("켜기", isOn: $draft.isActive)
      }
    }
    .formStyle(.grouped)
    .scrollContentBackground(.hidden)
    .background { DesignTokens.background.ignoresSafeArea() }
    .navigationTitle(isNew ? "새 루틴" : "루틴")
    #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
    #endif
    .toolbar {
      ToolbarItem(placement: .cancellationAction) {
        Button("취소") { dismiss() }
      }
      ToolbarItem(placement: .confirmationAction) {
        Button("저장") {
          var next = draft
          next.memo = memo
          Task { if await model.save(routine: next) { dismiss() } }
        }
      }
    }
    .task { await model.load() }
    .manageErrorAlert(model)
  }

  /// 저장된 카테고리가 목록에 없으면(삭제됨 등) 미분류로 보이되, 사용자가 바꾸기 전에는 저장된 값을 건드리지 않는다.
  private var categorySelection: Binding<UUID?> {
    Binding(
      get: { model.categories.contains { $0.id == draft.categoryId } ? draft.categoryId : nil },
      set: { draft.categoryId = $0 })
  }

  private var startDate: Binding<Date> {
    Binding(
      get: { draft.startDate.startOfDay ?? .now },
      set: { draft.startDate = CalendarDate($0) })
  }

  /// 요일을 켜고 끈다. 계약이 오름차순·중복 없음을 요구하므로 늘 정렬한 값으로 둔다.
  private func toggle(_ weekday: Int) {
    var days = Set(draft.weekdays)
    if days.contains(weekday) { days.remove(weekday) } else { days.insert(weekday) }
    draft.weekdays = days.sorted()
  }
}
