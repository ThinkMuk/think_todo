import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 맥 오늘 칸 머리의 제목과 부제. 화면 없이 표로 확인한다(설계 5절).
@Suite struct TodayColumnTextTests {
  private func date(_ month: Int, _ day: Int, year: Int = 2026) -> CalendarDate {
    CalendarDate(year: year, month: month, day: day)
  }

  /// 오늘은 2026-12-02(수요일)로 둔다.
  private let today = CalendarDate(year: 2026, month: 12, day: 2)

  // MARK: 제목

  @Test(arguments: [
    (12, 2, "오늘"),
    (12, 4, "12월 4일 금요일"),
    // 어제·내일도 제목은 날짜다(말로 쓰는 것은 부제).
    (12, 1, "12월 1일 화요일"),
    (12, 3, "12월 3일 목요일"),
    (11, 30, "11월 30일 월요일"),
    // 해가 달라도 연도는 쓰지 않는다.
    (1, 3, "1월 3일 일요일"),
  ])
  func titleIsTodayOrTheFullDay(month: Int, day: Int, expected: String) {
    let year = month == 1 ? 2027 : 2026
    #expect(TodayColumnText.title(date: date(month, day, year: year), today: today) == expected)
  }

  // MARK: 오늘로 돌아가는 단추

  /// 단추는 날짜 제목 바로 옆에 있다. 다른 날을 보는 중에 "오늘"이라고만 쓰면 그 날짜가 오늘이라는 말로 읽힌다.
  @Test(arguments: [(12, 2, "오늘"), (12, 3, "오늘로"), (12, 1, "오늘로"), (12, 9, "오늘로")])
  func returnButtonNamesTheMoveWhenAnotherDayIsShown(month: Int, day: Int, expected: String) {
    #expect(TodayColumnText.returnButtonTitle(date: date(month, day), today: today) == expected)
  }

  // MARK: 부제

  /// 오늘은 날짜 글을, 가까운 날은 말을, 먼 날은 개수만 쓴다.
  @Test(arguments: [
    // (날짜, 끝낸 수, 전체 수, 기대하는 부제)
    (date: (12, 2), done: 2, total: 9, expected: "12월 2일 수요일 · 2 / 9"),
    (date: (12, 4), done: 1, total: 4, expected: "모레 · 1 / 4"),
    (date: (12, 3), done: 0, total: 3, expected: "내일 · 0 / 3"),
    (date: (12, 1), done: 3, total: 3, expected: "어제 · 3 / 3"),
    (date: (11, 30), done: 1, total: 2, expected: "그제 · 1 / 2"),
    // 말이 있는 범위(±2일) 밖은 개수만이다.
    (date: (12, 5), done: 1, total: 4, expected: "1 / 4"),
    (date: (11, 29), done: 0, total: 1, expected: "0 / 1"),
    (date: (12, 25), done: 5, total: 6, expected: "5 / 6"),
  ])
  func subtitleHasTheLeadAndTheCount(
    date pair: (Int, Int), done: Int, total: Int, expected: String
  ) {
    let day = date(pair.0, pair.1)
    #expect(TodayColumnText.subtitle(date: day, today: today, done: done, total: total) == expected)
  }

  /// 할 일이 없을 때: 개수 자리에 "할 일 없음"을 쓴다. 말이 없는 먼 날도 부제가 비지 않는다(머리 높이가 날마다 달라지지 않게).
  @Test(arguments: [
    (date: (12, 2), expected: "12월 2일 수요일 · 할 일 없음"),
    (date: (12, 4), expected: "모레 · 할 일 없음"),
    (date: (12, 1), expected: "어제 · 할 일 없음"),
    (date: (12, 5), expected: "할 일 없음"),
    (date: (11, 29), expected: "할 일 없음"),
    (date: (12, 25), expected: "할 일 없음"),
  ])
  func emptyDayReadsNoTodos(date pair: (Int, Int), expected: String) {
    let day = date(pair.0, pair.1)
    #expect(TodayColumnText.subtitle(date: day, today: today, done: 0, total: 0) == expected)
  }

  /// 날짜를 막 바꿔 아직 읽는 중이면 개수 자리에 "불러오는 중"을 쓴다("할 일 없음"으로 잘못 읽히지 않게).
  @Test(arguments: [
    (date: (12, 2), expected: "12월 2일 수요일 · 불러오는 중"),
    (date: (12, 4), expected: "모레 · 불러오는 중"),
    (date: (12, 1), expected: "어제 · 불러오는 중"),
    (date: (12, 5), expected: "불러오는 중"),
  ])
  func loadingSubtitleHasNoCount(date pair: (Int, Int), expected: String) {
    #expect(TodayColumnText.loadingSubtitle(date: date(pair.0, pair.1), today: today) == expected)
  }

  /// 해가 바뀌어도 하루 차이는 말로 쓴다.
  @Test func wordsCrossTheYearBoundary() {
    let newYearsEve = date(12, 31)
    #expect(
      TodayColumnText.subtitle(date: date(1, 1, year: 2027), today: newYearsEve, done: 0, total: 2) == "내일 · 0 / 2")
    #expect(
      TodayColumnText.subtitle(date: date(1, 2, year: 2027), today: newYearsEve, done: 1, total: 2) == "모레 · 1 / 2")
    #expect(
      TodayColumnText.subtitle(date: date(1, 3, year: 2027), today: newYearsEve, done: 1, total: 2) == "1 / 2")
    let newYear = date(1, 1, year: 2027)
    #expect(TodayColumnText.subtitle(date: date(12, 31), today: newYear, done: 2, total: 3) == "어제 · 2 / 3")
    #expect(TodayColumnText.subtitle(date: date(12, 30), today: newYear, done: 2, total: 3) == "그제 · 2 / 3")
  }

  /// 오늘이 달마다 다르게 보이지 않는다: 오늘의 부제는 날짜 글(월·일·요일)이다.
  @Test func todayLeadIsTheFullDay() {
    let day = date(1, 5, year: 2027)
    #expect(TodayColumnText.subtitle(date: day, today: day, done: 0, total: 1) == "1월 5일 화요일 · 0 / 1")
  }
}
