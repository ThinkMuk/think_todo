import Foundation
import Observation
import SwiftUI
import ThinkTodoCore

/// 카테고리와 루틴 관리 화면의 상태. 목록 읽기와 저장·삭제는 모두 코어 `TodoService`를 거치고,
/// 이름·색·요일·`sortOrder` 같은 입력 규칙은 코어가 검사한다(앱은 코어가 던진 오류를 화면에 보인다).
@MainActor @Observable
final class ManageViewModel {
  private let service: TodoService

  private(set) var categories: [TodoCategory] = []
  private(set) var routines: [Routine] = []
  /// 화면이 알림으로 보이는 오류 문구. 없으면 nil.
  private(set) var errorMessage: String?

  /// 로컬 저장소를 바꾸는 쓰기(카테고리·루틴 저장과 삭제)가 성공한 뒤 불린다. 읽기와 실패한 쓰기에서는 부르지 않는다.
  /// `DayViewModel.onLocalChange`와 같은 신호이고, 연결은 `RootView`가 한곳에서 한다.
  var onLocalChange: @MainActor () -> Void

  /// 늦게 끝난 읽기가 나중에 시작한 읽기의 결과를 덮어쓰지 않게 한다.
  private var loadGeneration = 0

  init(service: TodoService, onLocalChange: @escaping @MainActor () -> Void = {}) {
    self.service = service
    self.onLocalChange = onLocalChange
  }

  // MARK: - 읽기

  func load() async {
    loadGeneration += 1
    let generation = loadGeneration
    do {
      let nextCategories = try await service.categories()
      let nextRoutines = try await service.routines()
      guard generation == loadGeneration else { return }
      categories = nextCategories
      routines = nextRoutines
    } catch {
      guard generation == loadGeneration else { return }
      errorMessage = Self.message(for: error)
    }
  }

  func dismissError() {
    errorMessage = nil
  }

  // MARK: - 새 입력의 기본값

  /// 이름이 빈 새 카테고리. 목록 맨 뒤에 놓이는 `sortOrder`와 고를 수 있는 첫 색을 담는다.
  func newCategoryDraft(now: Date = .now) -> TodoCategory {
    TodoCategory(
      id: UUID(), name: "", color: DesignTokens.categoryPalette[0].hex,
      sortOrder: Self.nextSortOrder(after: categories.map(\.sortOrder)), createdAt: now, updatedAt: now)
  }

  /// 제목이 빈 새 루틴. 기본은 매일(월~일)이고 오늘부터 시작한다.
  func newRoutineDraft(today: CalendarDate = .today(), now: Date = .now) -> Routine {
    Routine(
      id: UUID(), title: "", memo: nil, categoryId: nil, weekdays: Array(1...7), startDate: today,
      sortOrder: Self.nextSortOrder(after: routines.map(\.sortOrder)), isActive: true, createdAt: now, updatedAt: now)
  }

  // MARK: - 쓰기

  /// 저장하면 true. 코어가 거절하면(`invalidCategoryName` 등) 알림 문구를 두고 false.
  func save(category: TodoCategory) async -> Bool {
    await perform { try await self.service.save(category: category) }
  }

  /// 그 카테고리의 할 일은 지워지지 않고 미분류로 보인다(코어 규칙).
  func delete(category id: UUID) async {
    await perform { try await self.service.delete(category: id) }
  }

  /// 비운 메모는 빈 문자열이 아니라 메모 없음(nil)으로 저장한다. 나머지 검사(제목, 요일 등)는 코어가 한다.
  func save(routine: Routine) async -> Bool {
    var next = routine
    if next.memo?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true { next.memo = nil }
    return await perform { try await self.service.save(routine: next) }
  }

  /// 이미 받아들인 할 일은 그대로 남는다(코어 규칙).
  func delete(routine id: UUID) async {
    await perform { try await self.service.delete(routine: id) }
  }

  // MARK: - 내부

  /// 쓰기를 실행하고 성공하면 변경 신호를 보낸다. 성공·실패와 관계없이 다시 읽어 목록을 저장소와 맞춘다.
  @discardableResult
  private func perform(_ write: () async throws -> Void) async -> Bool {
    do {
      try await write()
      onLocalChange()
      await load()
      return true
    } catch {
      errorMessage = Self.message(for: error)
      await load()
      return false
    }
  }

  /// 목록 맨 뒤에 놓는 기본값. 서버가 받는 32비트 정수를 넘기지 않는다.
  private static func nextSortOrder(after existing: [Int]) -> Int {
    guard let largest = existing.max() else { return 0 }
    return min(largest + 1, Int(Int32.max))
  }

  private static func message(for error: any Error) -> String {
    guard let error = error as? TodoServiceError else {
      return "저장소를 읽거나 쓰지 못했습니다. \(error.localizedDescription)"
    }
    switch error {
    case .invalidCategoryName: return "카테고리 이름이 비어 있거나 너무 깁니다."
    case .invalidColor: return "고를 수 없는 색입니다."
    case .invalidTitle: return "제목이 비어 있거나 너무 깁니다."
    case .invalidWeekdays: return "요일을 하나 이상 골라 주세요."
    case .invalidMemo: return "메모에 쓸 수 없는 문자가 있습니다."
    case .notFound: return "이미 삭제되었습니다."
    default: return "저장하지 못했습니다."
    }
  }
}

extension View {
  /// 관리 화면의 오류 알림. 편집 시트 안에서도 떠야 하므로 시트와 목록이 각각 붙인다.
  func manageErrorAlert(_ model: ManageViewModel) -> some View {
    alert(
      "확인해 주세요",
      isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.dismissError() } })
    ) {
      Button("확인", role: .cancel) {}
    } message: {
      Text(model.errorMessage ?? "")
    }
  }
}
