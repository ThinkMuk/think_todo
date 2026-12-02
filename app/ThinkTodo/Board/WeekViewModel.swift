import Foundation
import Observation
import ThinkTodoCore

/// 주간 보드가 보이는 한 주의 상태. 그 주 7일을 `service.day`로 읽고, 요약(주간 띠 눈금, 카테고리별 개수)은 읽은 것에서 계산한다.
/// 읽기만 하므로 로컬 변경 신호는 보내지 않는다. 쓰기는 하루 화면(`DayViewModel`)이 하고 `AppScreens`가 다시 읽게 한다.
@MainActor @Observable
final class WeekViewModel {
  private let service: TodoService
  private let start: WeekStart

  /// 보이는 주의 7일.
  private(set) var days: [CalendarDate]
  /// `days`와 같은 순서의 하루 읽기. `load`가 끝나기 전에는 비어 있다.
  /// `show`로 주를 옮긴 뒤 `load`가 끝나기 전에는 이전 주의 것이 그대로 있다(`WeekSummary.Day.date`로 날짜를 맞춰 쓴다).
  private(set) var snapshots: [DaySnapshot] = []
  /// 삭제되지 않은 카테고리 전부(그 주에 할 일이 없는 것도 포함). `service.categories()`의 순서다.
  private(set) var categories: [TodoCategory] = []
  /// 화면이 알림으로 보이는 오류 문구. 없으면 nil.
  private(set) var errorMessage: String?

  /// 늦게 끝난 읽기가 나중에 시작한 읽기의 결과를 덮어쓰지 않게 한다.
  private var loadGeneration = 0

  init(service: TodoService, date: CalendarDate, start: WeekStart = .sunday) {
    self.service = service
    self.start = start
    days = WeekRange.containing(date, start: start)
  }

  /// 보이는 주를 `date`가 든 주로 맞춘다(다시 읽는 것은 `load`가 한다). 같은 주면 그대로 둔다.
  func show(_ date: CalendarDate) {
    let next = WeekRange.containing(date, start: start)
    guard next != days else { return }
    days = next
    // 옛 주를 읽던 중이면 그 결과가 들어와 새 주의 `days` 옆에 놓이지 않게 버린다.
    loadGeneration += 1
  }

  /// 선택한 거르기로 본 요약. 상태에서 계산할 뿐이라 따로 저장하지 않는다.
  func summary(filter: CategoryFilter) -> WeekSummary {
    WeekSummary.make(snapshots: snapshots, categories: categories, filter: filter)
  }

  func load() async {
    loadGeneration += 1
    let generation = loadGeneration
    let target = days
    do {
      // 7일과 카테고리를 다 읽은 뒤 한 번에 바꾼다(주가 절반만 새로워 보이지 않게).
      var next: [DaySnapshot] = []
      for date in target { next.append(try await service.day(date)) }
      let allCategories = try await service.categories()
      guard generation == loadGeneration else { return }
      snapshots = next
      categories = allCategories
    } catch {
      guard generation == loadGeneration else { return }
      errorMessage = "저장소를 읽지 못했습니다. \(error.localizedDescription)"
    }
  }

  func dismissError() {
    errorMessage = nil
  }
}
