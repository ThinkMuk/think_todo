import Foundation
import Observation
import ThinkTodoCore

/// 월 달력의 상태. 날짜별 진행(전체 수, 카테고리 색별 완료 수)은 코어 `monthProgress`가 세고, 앱은 칸 배치만 만든다.
/// 읽기만 하므로 로컬 변경 신호는 보내지 않는다.
@MainActor @Observable
final class MonthViewModel {
  private let service: TodoService

  private(set) var year: Int
  private(set) var month: Int
  /// 그 달에 할 일이 하나라도 있는 날의 진행. 루틴 후보와 삭제된 할 일은 들어 있지 않다.
  private(set) var progress: [CalendarDate: DayProgress] = [:]
  /// 화면이 알림으로 보이는 오류 문구. 없으면 nil.
  private(set) var errorMessage: String?

  /// 늦게 끝난 읽기가 나중에 시작한 읽기의 결과를 덮어쓰지 않게 한다.
  private var loadGeneration = 0

  init(service: TodoService, year: Int, month: Int) {
    self.service = service
    self.year = year
    self.month = month
  }

  convenience init(service: TodoService, today: CalendarDate = .today()) {
    self.init(service: service, year: today.year, month: today.month)
  }

  /// 일요일에 시작하는 한 주 7칸씩의 배치. 첫 주의 앞은 `nil`(빈 칸)로 채운다.
  var cells: [CalendarDate?] {
    let first = CalendarDate(year: year, month: month, day: 1)
    var days: [CalendarDate] = []
    var date = first
    while date.month == month {
      days.append(date)
      date = date.adding(days: 1)
    }
    // isoWeekday는 월=1 … 일=7이다. 일요일 시작이면 일=0, 월=1 … 토=6이 된다.
    return Array(repeating: nil, count: first.isoWeekday % 7) + days
  }

  /// 그 날의 진행. 할 일이 없는 날, 보이는 달이 아닌 날은 nil.
  func progress(on date: CalendarDate) -> DayProgress? {
    progress[date]
  }

  /// 달력에 보일 달을 `date`가 속한 달로 맞춘다(다시 읽는 것은 `load`가 한다).
  func show(_ date: CalendarDate) {
    year = date.year
    month = date.month
  }

  func load() async {
    loadGeneration += 1
    let generation = loadGeneration
    let (year, month) = (self.year, self.month)
    do {
      let next = try await service.monthProgress(year: year, month: month)
      guard generation == loadGeneration else { return }
      progress = next
    } catch {
      guard generation == loadGeneration else { return }
      errorMessage = "저장소를 읽지 못했습니다. \(error.localizedDescription)"
    }
  }

  func moveMonth(by months: Int) async {
    let index = year * 12 + (month - 1) + months
    let nextYear = index / 12
    // 계약이 받는 연도(0001~9999) 밖으로는 넘어가지 않는다.
    guard (1...9999).contains(nextYear) else { return }
    year = nextYear
    month = index % 12 + 1
    progress = [:]
    await load()
  }

  func goToThisMonth() async {
    show(.today())
    await load()
  }

  func dismissError() {
    errorMessage = nil
  }
}
