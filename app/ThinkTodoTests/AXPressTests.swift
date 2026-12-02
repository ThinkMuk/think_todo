#if os(macOS)
  import AppKit
  import Testing
  import ThinkTodoCore

  @testable import ThinkTodo

  /// 보조기술의 누르기(AXPress)가 마우스 클릭과 같은 일을 하는지(설계 8절).
  /// 이름은 읽혀도 누르기를 받지 못하던 칸이 두 가지였다. 사이드바 줄과 날짜 칸은 진짜 `Button`인데 바깥의
  /// `accessibilityElement(children: .ignore)`가 `Button`의 누르기를 지웠고, 할 일 행은 `onTapGesture`에 이름 있는 동작만 있어
  /// 기본 동작(누르기)이 없었다. 날짜 칸(`MonthView`)은 맥에서만 `.ignore`를 쓰지 않는다(iOS는 그대로). 보드를 화면 밖 창에 올려 접근성 트리에서 요소를 찾고,
  /// 보조기술이 하듯 `accessibilityPerformPress()`를 보낸 뒤 상태가 마우스를 눌렀을 때처럼 바뀌는지 본다.
  /// 실제 앱의 VoiceOver는 아니다. 같은 트리와 같은 호출을 쓴다는 것까지가 이 검사가 말해 주는 범위다.
  @MainActor
  @Suite(.serialized) struct AXPressTests {
    private let button = "AXButton"
    private let detail = "할 일 상세"

    private func date(_ day: Int) -> CalendarDate { CalendarDate(year: 2026, month: 12, day: day) }

    // MARK: 대조군

    /// 양성 대조군: 진짜 `Button`("다음 달")은 눌리고 달력이 다음 달로 넘어간다. 이게 깨지면 아래 검사는 아무것도 증명하지 못한다.
    @Test func realButtonPressMovesTheMonth() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let node = try #require(board.find(role: button, label: "다음 달"))
      #expect(board.press(node))
      await board.settle()
      #expect(board.screens.month.year == 2027)
      #expect(board.screens.month.month == 1)
    }

    /// 음성 대조군: 눌림을 받지 않는 요소(내용이 비어 꺼진 "할 일 추가")는 false를 돌려준다. 탐침이 거절을 볼 수 있다는 뜻이다.
    @Test func disabledButtonRefusesThePress() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let node = try #require(board.find(role: button, label: "할 일 추가"))
      #expect(!board.press(node))
    }

    // MARK: 사이드바

    @Test func categoryRowPressFiltersTheBoard() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let all = try #require(board.find(role: button, label: "전체"))
      let row = try #require(board.find(role: button, label: "공부"))
      #expect(all.isSelected)
      #expect(!row.isSelected)
      // 읽히는 값(이름, 개수)은 그대로다.
      #expect(row.value.hasSuffix("개"))
      #expect(board.press(row))
      await board.settle()
      #expect(try #require(board.find(role: button, label: "공부")).isSelected)
      #expect(!(try #require(board.find(role: button, label: "전체")).isSelected))
    }

    /// 사이드바의 큰 날짜: 다른 날로 옮겨 놓은 뒤 눌러 오늘로 돌아온다.
    @Test func bigDatePressReturnsToToday() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      await board.screens.pick(date(9))
      await board.settle()
      #expect(board.screens.picked.date == date(9))
      let head = try #require(board.find(role: button, label: "오늘 날짜, 12월 1일 화요일"))
      #expect(board.press(head))
      await board.settle()
      #expect(board.screens.picked.date == AXBoard.today)
    }

    /// 진행 상자는 읽기만 한다: 오늘의 "끝낸 수 / 전체 완료"가 글로 읽히고, 링 안의 숫자는 따로 읽히지 않는다.
    @Test func progressBoxReadsTodayCounts() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let briefing = board.screens.today.briefing
      let text = "\(briefing.doneCount) / \(briefing.totalCount) 완료"
      // 묶인 글은 이름이 아니라 값으로 읽힌다: "2 / 8 완료, 오늘 6개 남았고, …".
      #expect(board.nodes.contains { $0.value.contains(text) })
      #expect(!board.nodes.contains { $0.value == "\(briefing.doneCount)" || $0.label == "\(briefing.doneCount)" })
    }

    /// 주 카테고리 상자의 제목: 오늘이 든 주면 "이번 주", 다른 주를 고르면 그 주 첫날로 바뀐다.
    @Test func categoriesTitleFollowsTheShownWeek() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(board.contains(label: "이번 주 카테고리"))
      await board.screens.pick(date(9))
      await board.settle()
      #expect(board.contains(label: "12월 6일 주 카테고리"))
      #expect(!board.contains(label: "이번 주 카테고리"))
    }

    // MARK: 날짜 칸

    /// 한 날짜 칸이 읽히는 이름: 날짜, 할 일이 있으면 ", N개 중 M개 완료"(`MonthView`와 같은 규칙).
    private func dayLabel(_ board: AXBoard, _ day: Int) -> String {
      let text = MacText.fullDay(date(day))
      guard let progress = board.screens.month.progress(on: date(day)) else { return text }
      return "\(text), \(progress.total)개 중 \(progress.done)개 완료"
    }

    /// 달력 상자의 날짜 칸(`MonthView`): 날짜마다 버튼이 하나, 고른 날은 선택 표시가 읽히고, 누르면 그날을 고른다.
    @Test func calendarDayPressPicksTheDate() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let todayLabel = dayLabel(board, 1)
      let cellLabel = dayLabel(board, 9)
      #expect(board.count(role: button, label: todayLabel) == 1)
      #expect(board.count(role: button, label: cellLabel) == 1)
      let picked = try #require(board.find(role: button, label: todayLabel))
      #expect(picked.isSelected)
      let cell = try #require(board.find(role: button, label: cellLabel))
      #expect(!cell.isSelected)
      #expect(board.press(cell))
      await board.settle()
      #expect(board.screens.picked.date == date(9))
      #expect(try #require(board.find(role: button, label: cellLabel)).isSelected)
      #expect(!(try #require(board.find(role: button, label: todayLabel)).isSelected))
    }

    // MARK: 오늘 칸 머리

    private func hasText(_ board: AXBoard, _ text: String) -> Bool {
      board.nodes.contains { $0.value == text || $0.label == text }
    }

    /// 머리 글은 고른 날을 따른다: 오늘은 날짜 글과 개수, 다른 날은 날짜 제목과 말("내일")이 든 부제.
    @Test func headTextFollowsThePickedDay() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let today = CategoryFilter.all.counts(in: board.screens.picked.snapshot)
      #expect(hasText(board, "12월 1일 화요일 · \(today.done) / \(today.total)"))

      await board.screens.pick(date(2))
      await board.settle()
      let next = CategoryFilter.all.counts(in: board.screens.picked.snapshot)
      #expect(hasText(board, "12월 2일 수요일"))
      #expect(hasText(board, "내일 · \(next.done) / \(next.total)") || hasText(board, "내일 · 할 일 없음"))
    }

    /// 양성 대조군이자 본 검사: `›`와 `‹`는 하루씩 옮긴다.
    @Test func dayArrowsMoveOneDay() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let next = try #require(board.find(role: button, label: "다음 날"))
      #expect(board.press(next))
      await board.settle()
      #expect(board.screens.picked.date == date(2))

      let previous = try #require(board.find(role: button, label: "이전 날"))
      #expect(board.press(previous))
      await board.settle()
      #expect(board.screens.picked.date == AXBoard.today)
      let again = try #require(board.find(role: button, label: "이전 날"))
      #expect(board.press(again))
      await board.settle()
      #expect(board.screens.picked.date == CalendarDate(year: 2026, month: 11, day: 30))
    }

    /// 다른 날을 보면 "오늘" 단추가 눌리고, 누르면 오늘로 돌아온다.
    @Test func todayButtonReturnsToToday() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      await board.screens.pick(date(9))
      await board.settle()
      let node = try #require(board.find(role: button, label: "오늘로"))
      #expect(board.press(node))
      await board.settle()
      #expect(board.screens.picked.date == AXBoard.today)
    }

    /// 음성 대조군: 오늘을 보는 중이면 "오늘" 단추는 눌리지 않는다(숨은 ⌘T 단추와 이름이 겹치지도 않는다).
    @Test func todayButtonRefusesThePressOnToday() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(board.count(role: button, label: "오늘로") == 1)
      let node = try #require(board.find(role: button, label: "오늘로"))
      #expect(!board.press(node))
      await board.settle()
      #expect(board.screens.picked.date == AXBoard.today)
    }

    /// 날을 옮기면 앞 날의 상세는 닫힌다(마우스로 옮길 때와 같다).
    @Test func movingTheDayClosesTheDetail() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let row = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.contains(label: detail))

      let next = try #require(board.find(role: button, label: "다음 날"))
      #expect(board.press(next))
      await board.settle()
      #expect(!board.contains(label: detail))
    }

    // MARK: 행

    /// 오늘 칸의 행: 행을 누르면 상세 칸이 열리고, 다시 누르면 닫힌다(마우스와 같다).
    @Test func pickedRowPressOpensAndClosesTheDetail() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(!board.contains(label: detail))
      let row = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.contains(label: detail))

      let again = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      #expect(board.press(again))
      await board.settle()
      #expect(!board.contains(label: detail))
    }

    /// 밀린 일은 창 폭과 상관없이 오늘 칸 안에 그려진다(좁은 창과 넓은 창 모두).
    @Test(arguments: [CGSize(width: 1280, height: 800), CGSize(width: 1512, height: 950)])
    func pickedOverdueRowPressOpensTheDetail(size: CGSize) async throws {
      let board = try await AXBoard.open(size: size)
      defer { board.close() }
      let row = try #require(board.find(role: button, label: "전공 책 4장 요약", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.contains(label: detail))
    }

    /// 밀린 일 묶음은 오늘을 고른 때만 오늘 칸에 있다. 다른 날을 고르면 사라진다.
    @Test func overdueRowsAreOnlyOnTheTodayColumn() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(board.find(role: button, label: "전공 책 4장 요약", under: "고른 날") != nil)
      await board.screens.pick(date(9))
      await board.settle()
      #expect(board.find(role: button, label: "전공 책 4장 요약") == nil)
    }

    // MARK: 칸 구성

    /// 넓은 창은 오늘 · 읽을거리 · 채용. 곁 칸은 없다.
    @Test func wideWindowShowsReadingAndJobsColumns() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(board.contains(label: "읽을거리"))
      #expect(board.contains(label: "채용공고"))
      #expect(!board.contains(label: detail))
    }

    /// 좁은 창은 오늘 · 곁 칸(읽을거리 자리표시). 채용 칸은 없다.
    @Test func compactWindowShowsOnlyTheAside() async throws {
      let board = try await AXBoard.open(size: CGSize(width: 1280, height: 800))
      defer { board.close() }
      #expect(board.count(label: "읽을거리") == 1)
      #expect(!board.contains(label: "채용공고"))
    }

    /// 넓은 창에서 할 일을 고르면 상세가 읽을거리 자리를 대신하고 채용은 남는다.
    @Test func detailReplacesTheReadingColumnInAWideWindow() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let row = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.contains(label: detail))
      #expect(!board.contains(label: "읽을거리"))
      #expect(board.contains(label: "채용공고"))
    }

    // MARK: 체크 칸은 따로 눌린다

    /// 행 전체가 눌림을 받게 되어도 체크 칸은 제 일을 한다: 완료가 바뀌고 상세는 열리지 않는다.
    @Test func checkToggleStaysSeparateFromTheRow() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(board.find(role: button, label: "완료 취소", under: "운영체제 복습") == nil)
      let toggle = try #require(board.find(role: button, label: "완료로 표시", under: "운영체제 복습"))
      #expect(board.press(toggle))
      await board.settle()
      // 그 행의 체크 칸만 "완료 취소"로 바뀐다(다른 행의 완료 취소와 섞이지 않게 행 이름으로 좁힌다).
      #expect(board.find(role: button, label: "완료 취소", under: "운영체제 복습") != nil)
      #expect(board.find(role: button, label: "완료로 표시", under: "운영체제 복습") == nil)
      #expect(!board.contains(label: detail))
    }

    @Test func overdueCheckToggleStaysSeparateFromTheRow() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let before = board.count(role: button, label: "완료로 표시")
      let toggle = try #require(
        board.find(role: button, label: "완료로 표시", under: "전공 책 4장 요약", index: 0))
      #expect(board.press(toggle))
      await board.settle()
      #expect(!board.contains(label: detail))
      #expect(board.count(role: button, label: "완료로 표시") < before)
    }
  }
#endif
