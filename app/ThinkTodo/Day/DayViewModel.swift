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
  /// 오늘 앞선 14일(`PastTodos.windowDays`)의 할 일. `includesPast`가 꺼져 있으면 늘 비어 있다.
  private(set) var past: [PastTodo] = []
  /// 이번에 체크를 바꾼 할 일의 id. 그 행은 자리를 정리하기(`settle`) 전까지 제자리에 남는다. 저장하지 않는다.
  private(set) var kept: Set<UUID> = []

  /// 오늘 탭의 모델만 켠다. 지난 할 일을 읽고, 체크한 행을 제자리에 남긴다.
  private let includesPast: Bool

  /// 로컬 저장소를 바꾸는 쓰기(추가, 완료 토글, 삭제, 순서, 수정, 미루기, 후보 처리)가 성공한 뒤 불린다.
  /// 읽기(`load`)와 실패한 쓰기에서는 부르지 않는다. A4의 SyncScheduler가 여기에 동기화 예약을 건다.
  var onLocalChange: @MainActor () -> Void

  /// 늦게 끝난 읽기가 나중에 시작한 읽기의 결과를 덮어쓰지 않게 한다.
  private var loadGeneration = 0
  /// 체크를 바꾸는 쓰기가 성공했지만 아직 `kept`에 넣지 않은 id. 그 쓰기 뒤에 읽은 결과가 들어올 때 함께 반영한다.
  /// 쓰기 직후 곧바로 `kept`를 바꾸면, 다른 화면의 다시 읽기가 끼어들어 옛 `snapshot`과 새 `kept`가 한 프레임 섞여 보일 수 있다.
  private var pendingFlips: Set<UUID> = []

  init(
    service: TodoService, date: CalendarDate = .today(), includesPast: Bool = false,
    onLocalChange: @escaping @MainActor () -> Void = {}
  ) {
    self.service = service
    self.date = date
    self.includesPast = includesPast
    self.onLocalChange = onLocalChange
    snapshot = DaySnapshot.make(date: date, categories: [], todos: [], routines: [], skips: [])
  }

  /// 고른 날짜의 읽기가 끝났는지. 날짜를 막 바꿔 아직 읽는 중이면 false다.
  /// 읽기가 실패해도 false로 남는다(앞 날짜의 줄을 새 날짜 아래 다시 보이지 않기 위해서다).
  var isSettled: Bool { snapshot.date == date }

  /// 화면이 그릴 스냅샷. 읽는 중이면 고른 날짜의 빈 스냅샷이다(앞 날짜의 줄이 새 날짜 아래 보이지 않게).
  /// 줄·개수·후보를 그리는 화면은 `snapshot` 대신 이것을 읽는다.
  var shown: DaySnapshot {
    isSettled ? snapshot : DaySnapshot.make(date: date, categories: [], todos: [], routines: [], skips: [])
  }

  /// 화면에 그릴 세 섹션과 맨 위 문장. 상태에서 계산할 뿐이라 따로 저장하지 않는다.
  /// 지난 할 일(`past`)은 날짜를 옮겨도 비우지 않는다(오늘 모델은 자정에만 옮겨 가고, 밀린 일 행이 깜박이면 열린 상세가 닫힌다).
  var briefing: TodayBriefing {
    TodayBriefing.make(snapshot: shown, past: past, kept: kept)
  }

  /// 그날의 할 일에서, 없으면 지난 할 일에서 찾는다(밀린 일 행의 상세가 연다).
  func todo(id: UUID) -> Todo? {
    snapshot.groups.lazy.flatMap(\.todos).first { $0.id == id }
      ?? past.first { $0.id == id }?.todo
  }

  /// 체크를 바꾼 행을 제자리에 두던 것을 끝낸다. 끝낸 지난 할 일은 목록에서 빠지고, 오늘 할 일은 제 섹션으로 옮겨 간다.
  /// 아직 `kept`에 넣지 않은 체크도 함께 놓는다(뒤늦은 읽기가 방금 놓은 행을 되살리지 않게).
  func settle() {
    kept.removeAll()
    pendingFlips.removeAll()
  }

  // MARK: - 읽기

  func load() async {
    loadGeneration += 1
    let generation = loadGeneration
    let target = date
    do {
      // 저장소를 한 번만 좁게 읽는다(그날과 지난 14일 할 일, 카테고리, 루틴). 전부 읽는 길은 쓰지 않는다.
      let next = try await service.dayView(target, pastDays: includesPast ? PastTodos.windowDays : nil)
      guard generation == loadGeneration else { return }
      // 그날 할 일과 지난 할 일은 같은 읽기에서 함께 바꾼다(한쪽만 새로워 보이지 않게).
      snapshot = next.snapshot
      categories = next.categories
      past = next.past
      kept.formSymmetricDifference(pendingFlips)
      pendingFlips.removeAll()
    } catch {
      guard generation == loadGeneration else { return }
      errorMessage = Self.message(for: error)
    }
  }

  /// 날짜를 옮기면 자리에 남기던 행은 놓는다(날이 바뀌면 어제 끝낸 일은 더 밀린 일이 아니다).
  func select(_ newDate: CalendarDate) async {
    date = newDate
    kept.removeAll()
    pendingFlips.removeAll()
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

  /// 오늘 모델(`includesPast`)은 쓰기가 성공하면 그 행을 `kept`에 넣거나 뺀다(다시 누르면 제자리로 돌아온다).
  func toggle(_ id: UUID) async {
    await perform {
      try await self.service.toggleDone(id)
      if self.includesPast { self.pendingFlips.formSymmetricDifference([id]) }
    }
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
  /// 오늘 모델은 옮긴 행을 `kept`에서 뺀다(체크해 둔 밀린 일을 오늘로 미뤄도 "남은 일"에 완료 모양으로 남지 않는다).
  func postpone(_ id: UUID, to target: CalendarDate) async -> Bool {
    await perform {
      try await self.service.postpone(id, to: target)
      if self.includesPast {
        self.kept.remove(id)
        self.pendingFlips.remove(id)
      }
    }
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
