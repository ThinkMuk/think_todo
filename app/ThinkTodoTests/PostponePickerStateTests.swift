import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 미루기 날짜 고르기의 상태(설계 6.2·6.4): 처음 고른 날, 고르기·이동, 빠른 선택, 두 번 누르기, 옮기기, 글자.
@Suite struct PostponePickerStateTests {
  /// 오늘 = 2026-12-01(화).
  private let today = day(2026, 12, 1)
  private let start = Date(timeIntervalSinceReferenceDate: 1_000)
  private let interval: TimeInterval = 0.5

  private func state(todo: CalendarDate) -> PostponePickerState {
    PostponePickerState(todoDate: todo, today: today)
  }

  // MARK: 처음

  @Test func startsOnThePickerDefault() {
    #expect(state(todo: today).selected == day(2026, 12, 2))
    #expect(state(todo: day(2026, 12, 5)).selected == day(2026, 12, 6))
    #expect(state(todo: day(2026, 11, 20)).selected == day(2026, 12, 2))
  }

  @Test func keepsTheTodayOriginAndShortcutsOfThePlan() {
    let picker = state(todo: day(2026, 12, 5))
    #expect(picker.origin == day(2026, 12, 5))
    #expect(picker.rules.today == today)
    #expect(picker.shortcuts == PostponePlan.make(todoDate: day(2026, 12, 5), today: today).shortcuts)
  }

  @Test func startsOnTodayWhenTheDefaultIsPastTheContractRange() {
    // 원래 날짜가 맨 끝 날이면 다음 날이 계약 범위 밖이다. 고를 수 있는 날(오늘)에서 시작한다.
    #expect(state(todo: day(9999, 12, 31)).selected == today)
  }

  @Test func startsOnTomorrowWhenTodayIsTheOrigin() {
    // 오늘의 할 일은 내일에서 시작한다(오늘은 원래 날짜라 고를 수 없다).
    let picker = state(todo: today)
    #expect(picker.selected == day(2026, 12, 2))
    #expect(picker.isSelectable(picker.selected))
  }

  // MARK: 고르기·이동

  @Test func selectingASelectableDayChangesTheSelection() {
    var picker = state(todo: day(2026, 12, 5))
    let result1 = picker.select(day(2026, 12, 9))
    #expect(result1)
    #expect(picker.selected == day(2026, 12, 9))
  }

  @Test func selectingBeforeTodayOrTheOriginIsRefused() {
    var picker = state(todo: day(2026, 12, 5))
    let result2 = picker.select(day(2026, 11, 30))
    #expect(!result2)
    let result3 = picker.select(day(2026, 12, 5))
    #expect(!result3)
    #expect(picker.selected == day(2026, 12, 6))
  }

  @Test func selectingTodayIsAllowedWhenTheTodoIsOverdue() {
    var picker = state(todo: day(2026, 11, 20))
    let result4 = picker.select(today)
    #expect(result4)
    #expect(picker.selected == today)
  }

  @Test func movesFollowTheDateRules() {
    var picker = state(todo: day(2026, 12, 10))
    let result5 = picker.select(day(2026, 12, 9))
    #expect(result5)
    picker.move(.day(1))  // 12/10은 원래 날짜라 건너뛴다.
    #expect(picker.selected == day(2026, 12, 11))
    picker.move(.month(1))
    #expect(picker.selected == day(2027, 1, 11))
    picker.move(.today)
    #expect(picker.selected == today)
    picker.move(.day(-1))  // 오늘 이전으로는 가지 않는다.
    #expect(picker.selected == today)
  }

  // MARK: 빠른 선택

  @Test func choosingAShortcutOnlyChangesTheSelection() {
    var picker = state(todo: today)
    let shortcut = picker.shortcuts[2]  // 다음 주 월요일 12/7
    picker.choose(shortcut)
    #expect(picker.selected == day(2026, 12, 7))
    // 고르기만 했을 뿐 옮기지 않았다.
    #expect(!picker.isMoving)
    let result6 = picker.requestMove()
    #expect(result6 == day(2026, 12, 7))
  }

  @Test func choosingAShortcutInAnotherMonthSelectsIt() {
    var picker = PostponePickerState(todoDate: day(2026, 12, 31), today: day(2026, 12, 31))
    picker.choose(picker.shortcuts[0])
    #expect(picker.selected == day(2027, 1, 1))
    #expect(!picker.isSelectedVisible(year: 2026, month: 12))
    #expect(picker.isSelectedVisible(year: 2027, month: 1))
  }

  @Test func choosingAnUnusableShortcutIsIgnored() {
    var picker = state(todo: day(2026, 12, 5))
    let before = picker.selected
    picker.choose(PostponePlan.Shortcut(title: "어제", date: day(2026, 11, 30), caption: "11/30 월"))
    #expect(picker.selected == before)
  }

  // MARK: 두 번 누르기

  @Test func aFirstTapSelectsAndDoesNotMove() {
    var picker = state(todo: day(2026, 12, 5))
    let result7 = picker.tap(day(2026, 12, 9), at: start, doubleClickInterval: interval)
    #expect(result7 == .selected)
    #expect(picker.selected == day(2026, 12, 9))
  }

  @Test func twoTapsOnTheSameDayWithinTheIntervalMove() {
    var picker = state(todo: day(2026, 12, 5))
    _ = picker.tap(day(2026, 12, 9), at: start, doubleClickInterval: interval)
    let outcome = picker.tap(day(2026, 12, 9), at: start.addingTimeInterval(0.3), doubleClickInterval: interval)
    #expect(outcome == .move)
    #expect(picker.selected == day(2026, 12, 9))
  }

  @Test func twoTapsAtTheIntervalEdgeStillMove() {
    var picker = state(todo: day(2026, 12, 5))
    _ = picker.tap(day(2026, 12, 9), at: start, doubleClickInterval: interval)
    let result8 = picker.tap(day(2026, 12, 9), at: start.addingTimeInterval(interval), doubleClickInterval: interval)
    #expect(result8 == .move)
  }

  @Test func twoTapsTooFarApartOnlySelect() {
    var picker = state(todo: day(2026, 12, 5))
    _ = picker.tap(day(2026, 12, 9), at: start, doubleClickInterval: interval)
    let later = start.addingTimeInterval(interval + 0.1)
    let result9 = picker.tap(day(2026, 12, 9), at: later, doubleClickInterval: interval)
    #expect(result9 == .selected)
    // 늦은 두 번째 누름이 다시 첫 번째 누름이 된다.
    let result10 = picker.tap(day(2026, 12, 9), at: later.addingTimeInterval(0.2), doubleClickInterval: interval)
    #expect(result10 == .move)
  }

  @Test func tapsOnDifferentDaysDoNotMove() {
    var picker = state(todo: day(2026, 12, 5))
    _ = picker.tap(day(2026, 12, 9), at: start, doubleClickInterval: interval)
    let outcome = picker.tap(day(2026, 12, 12), at: start.addingTimeInterval(0.1), doubleClickInterval: interval)
    #expect(outcome == .selected)
    #expect(picker.selected == day(2026, 12, 12))
    // 12/12를 곧바로 한 번 더 누르면 그때는 두 번 누름이다.
    let result11 = picker.tap(day(2026, 12, 12), at: start.addingTimeInterval(0.2), doubleClickInterval: interval)
    #expect(result11 == .move)
  }

  @Test func tappingAnUnselectableDayIsIgnoredAndBreaksTheDoubleTap() {
    var picker = state(todo: day(2026, 12, 5))
    _ = picker.tap(day(2026, 12, 9), at: start, doubleClickInterval: interval)
    let result12 = picker.tap(day(2026, 12, 5), at: start.addingTimeInterval(0.1), doubleClickInterval: interval)
    #expect(result12 == .ignored)
    let result13 = picker.tap(day(2026, 11, 30), at: start.addingTimeInterval(0.15), doubleClickInterval: interval)
    #expect(result13 == .ignored)
    #expect(picker.selected == day(2026, 12, 9))
    // 사이에 낀 무시된 누름 때문에 12/9의 두 번째 누름은 두 번 누름이 아니다.
    let result14 = picker.tap(day(2026, 12, 9), at: start.addingTimeInterval(0.2), doubleClickInterval: interval)
    #expect(result14 == .selected)
  }

  @Test func aThirdTapAfterAMovingDoubleTapStartsOver() {
    var picker = state(todo: day(2026, 12, 5))
    _ = picker.tap(day(2026, 12, 9), at: start, doubleClickInterval: interval)
    let result15 = picker.tap(day(2026, 12, 9), at: start.addingTimeInterval(0.1), doubleClickInterval: interval)
    #expect(result15 == .move)
    let result16 = picker.tap(day(2026, 12, 9), at: start.addingTimeInterval(0.2), doubleClickInterval: interval)
    #expect(result16 == .selected)
  }

  @Test func keyboardAndShortcutChangesBreakTheDoubleTap() {
    var picker = state(todo: day(2026, 12, 5))
    _ = picker.tap(day(2026, 12, 9), at: start, doubleClickInterval: interval)
    picker.move(.day(1))
    picker.move(.day(-1))
    let result17 = picker.tap(day(2026, 12, 9), at: start.addingTimeInterval(0.1), doubleClickInterval: interval)
    #expect(result17 == .selected)
  }

  // MARK: 옮기기

  @Test func requestMoveGivesTheSelectedDayOnlyOnce() {
    var picker = state(todo: day(2026, 12, 5))
    let result18 = picker.select(day(2026, 12, 9))
    #expect(result18)
    #expect(!picker.isMoving)
    let result19 = picker.requestMove()
    #expect(result19 == day(2026, 12, 9))
    #expect(picker.isMoving)
    // Return과 "옮기기"가 겹쳐 눌려도 한 번만 옮긴다.
    let result20 = picker.requestMove()
    #expect(result20 == nil)
  }

  @Test func nothingChangesAfterMoving() {
    var picker = state(todo: day(2026, 12, 5))
    _ = picker.requestMove()
    let result21 = picker.select(day(2026, 12, 9))
    #expect(!result21)
    picker.move(.day(1))
    picker.choose(picker.shortcuts[1])
    let result22 = picker.tap(day(2026, 12, 9), at: start, doubleClickInterval: interval)
    #expect(result22 == .ignored)
    #expect(picker.selected == day(2026, 12, 6))
  }

  // MARK: 글자

  @Test func originTextNamesTheOriginalDay() {
    // 2026-12-05는 토요일이다.
    #expect(state(todo: day(2026, 12, 5)).originText == "12월 5일 토요일에서")
  }

  @Test func selectedTextNamesTheSelectedDay() {
    var picker = state(todo: day(2026, 12, 5))
    #expect(picker.selectedText == "12월 6일 일요일로")
    let result23 = picker.select(day(2026, 12, 9))
    #expect(result23)
    #expect(picker.selectedText == "12월 9일 수요일로")
  }

  // MARK: 보이는 달

  @Test func selectedIsVisibleOnlyInItsOwnMonth() {
    var picker = state(todo: day(2026, 12, 5))
    #expect(picker.isSelectedVisible(year: 2026, month: 12))
    #expect(!picker.isSelectedVisible(year: 2027, month: 1))
    let result24 = picker.select(day(2027, 1, 5))
    #expect(result24)
    #expect(picker.isSelectedVisible(year: 2027, month: 1))
    #expect(!picker.isSelectedVisible(year: 2026, month: 12))
  }
}

private func day(_ year: Int, _ month: Int, _ day: Int) -> CalendarDate {
  CalendarDate(year: year, month: month, day: day)
}
