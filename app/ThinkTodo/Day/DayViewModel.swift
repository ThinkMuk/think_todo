import Foundation
import Observation
import SwiftUI
import ThinkTodoCore

/// 하루 화면의 상태. 읽기와 쓰기는 모두 코어 `TodoService`를 거치고, 병합·id·시각 규칙은 코어가 정한다.
/// 쓰기가 끝나면 서비스에서 그 날을 다시 읽어 `snapshot`을 바꾼다(앱이 화면 상태를 따로 계산하지 않는다).
@MainActor @Observable
final class DayViewModel {
  private let service: TodoService

  private(set) var date: CalendarDate
  private(set) var snapshot: DaySnapshot
  /// 삭제되지 않은 카테고리 전부(그날 할 일이 없는 것도 포함). 상세 화면의 카테고리 선택이 쓴다.
  private(set) var categories: [TodoCategory] = []
  /// 화면이 알림으로 보이는 오류 문구. 없으면 nil.
  private(set) var errorMessage: String?

  /// 로컬 저장소를 바꾸는 쓰기(추가, 완료 토글, 삭제, 순서, 수정, 미루기, 후보 처리)가 성공한 뒤 불린다.
  /// 읽기(`load`)와 실패한 쓰기에서는 부르지 않는다. A4의 SyncScheduler가 여기에 동기화 예약을 건다.
  var onLocalChange: @MainActor () -> Void

  /// 늦게 끝난 읽기가 나중에 시작한 읽기의 결과를 덮어쓰지 않게 한다.
  private var loadGeneration = 0

  init(service: TodoService, date: CalendarDate = .today(), onLocalChange: @escaping @MainActor () -> Void = {}) {
    self.service = service
    self.date = date
    self.onLocalChange = onLocalChange
    snapshot = DaySnapshot.make(date: date, categories: [], todos: [], routines: [], skips: [])
  }

  func todo(id: UUID) -> Todo? {
    snapshot.groups.lazy.flatMap(\.todos).first { $0.id == id }
  }

  // MARK: - 읽기

  func load() async {
    loadGeneration += 1
    let generation = loadGeneration
    do {
      let next = try await service.day(date)
      let allCategories = try await service.categories()
      guard generation == loadGeneration else { return }
      snapshot = next
      categories = allCategories
    } catch {
      guard generation == loadGeneration else { return }
      errorMessage = Self.message(for: error)
    }
  }

  func select(_ newDate: CalendarDate) async {
    date = newDate
    await load()
  }

  func moveDay(by days: Int) async {
    await select(date.adding(days: days))
  }

  func goToToday() async {
    await select(.today())
  }

  func dismissError() {
    errorMessage = nil
  }

  // MARK: - 쓰기

  /// 제목 검사는 코어가 한다(`invalidTitle`). 실패하면 알림 문구를 두고 false.
  func addTodo(title: String, categoryId: UUID?) async -> Bool {
    let target = date
    return await perform { _ = try await self.service.addTodo(title: title, date: target, categoryId: categoryId) }
  }

  func toggle(_ id: UUID) async {
    await perform { try await self.service.toggleDone(id) }
  }

  func delete(_ id: UUID) async {
    await perform { try await self.service.delete(todo: id) }
  }

  /// 한 그룹(`categoryId`가 같은 묶음, nil은 미분류) 안에서 `source` 위치의 할 일을 `destination` 앞으로 옮긴다.
  /// 인자는 SwiftUI `onMove`와 같다(`destination`은 옮기기 전 배열 기준 삽입 위치).
  func moveTodos(categoryId: UUID?, from source: IndexSet, to destination: Int) async {
    guard let group = snapshot.groups.first(where: { $0.category?.id == categoryId }) else { return }
    var ids = group.todos.map(\.id)
    ids.move(fromOffsets: source, toOffset: destination)
    guard ids != group.todos.map(\.id) else { return }
    await perform { try await self.service.reorder(ids: ids) }
  }

  /// 상세 화면에서 사용자가 바꾼 제목, 메모, 카테고리만 저장한다. `original`은 화면이 열렸을 때(또는 마지막으로 저장했을 때)의
  /// 값이고, `edited`는 지금 입력한 값이다. 둘이 다른 필드만 저장소의 *현재* 기록에 반영하므로, 화면을 열어 둔 사이 동기화로 들어온
  /// 다른 기기의 완료·날짜 변경을 되돌리지 않는다. 비운 메모는 빈 문자열이 아니라 메모 없음(nil)으로 본다.
  /// 바뀐 것이 없으면 쓰지 않는다(변경 신호도 보내지 않는다). 그사이 지워진 할 일이면 아무것도 하지 않고 알리지도 않는다.
  func save(from original: Todo, to edited: Todo) async -> Bool {
    var before = original
    var after = edited
    before.memo = Self.normalizedMemo(before.memo)
    after.memo = Self.normalizedMemo(after.memo)
    do {
      if try await service.update(from: before, to: after) { onLocalChange() }
      await load()
      return true
    } catch TodoServiceError.notFound {
      await load()
      return true
    } catch {
      errorMessage = Self.message(for: error)
      await load()
      return false
    }
  }

  /// 할 일을 `target` 날짜로 옮긴다(복사가 아니다). 코어가 도착한 날의 맨 뒤에 놓는다.
  func postpone(_ id: UUID, to target: CalendarDate) async -> Bool {
    await perform { try await self.service.postpone(id, to: target) }
  }

  func accept(_ routine: Routine) async {
    let target = date
    await perform { _ = try await self.service.accept(routine: routine, on: target) }
  }

  func skip(_ routine: Routine) async {
    let target = date
    await perform { try await self.service.skip(routine: routine, on: target) }
  }

  // MARK: - 내부

  /// 쓰기를 실행하고 성공하면 변경 신호를 보낸다. 성공·실패와 관계없이 다시 읽어 화면을 저장소와 맞춘다
  /// (예: 동기화로 이미 지워진 할 일, 이미 결정된 후보).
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

  /// 공백뿐인 메모는 메모 없음으로 본다.
  private static func normalizedMemo(_ memo: String?) -> String? {
    memo?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true ? nil : memo
  }

  private static func message(for error: any Error) -> String {
    guard let error = error as? TodoServiceError else {
      return "저장소를 읽거나 쓰지 못했습니다. \(error.localizedDescription)"
    }
    switch error {
    case .invalidTitle: return "제목이 비어 있거나 너무 깁니다."
    case .invalidMemo: return "메모에 쓸 수 없는 문자가 있습니다."
    case .notFound: return "이미 삭제된 할 일입니다."
    case .alreadyDecided: return "이미 처리된 루틴 후보입니다."
    default: return "저장하지 못했습니다."
    }
  }
}
