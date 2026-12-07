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

    /// 날을 옮겨 할 일이 그 날에 없으면 열려 있던 상세 시트는 닫힌다(고른 할 일이 사라진 것과 같다).
    @Test func movingTheDayClosesTheDetail() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let row = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.hasSheet)
      #expect(board.contains(label: detail))

      let next = try #require(board.find(role: button, label: "다음 날"))
      #expect(board.press(next))
      await board.settle(1.2)
      #expect(!board.hasSheet)
      #expect(!board.contains(label: detail))
    }

    // MARK: 행

    /// 오늘 칸의 행: 행을 누르면 상세가 시트로 열리고, 시트의 "닫기"가 닫는다(마우스와 같다).
    @Test func pickedRowPressOpensTheDetailSheetAndCloseDismissesIt() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(!board.hasSheet)
      #expect(!board.contains(label: detail))
      let row = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.hasSheet)
      #expect(board.contains(label: detail))

      #expect(board.press(try #require(lastButton(board, "닫기"))))
      await board.settle(1.2)
      #expect(!board.hasSheet)
      #expect(!board.contains(label: detail))
    }

    /// 시트 머리에는 그 날짜가, 아래 줄에는 삭제·미루기·완료가 있고, "완료"도 시트를 닫는다.
    @Test func detailSheetHasDateHeaderAndABottomRow() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let dateText = MacText.fullDay(AXBoard.today)
      let before = board.nodes.filter { $0.value == dateText || $0.label == dateText }.count
      let row = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.hasSheet)
      // 시트 머리의 날짜 글이 보드에 이미 있던 것에 더해진다.
      #expect(board.nodes.filter { $0.value == dateText || $0.label == dateText }.count > before)
      #expect(lastButton(board, "삭제") != nil)
      #expect(lastButton(board, "날짜 골라 미루기") != nil)

      #expect(board.press(try #require(lastButton(board, "완료"))))
      await board.settle(1.2)
      #expect(!board.hasSheet)
    }

    /// 시트의 삭제는 할 일을 지우고 시트를 닫는다.
    @Test func deletingFromTheDetailSheetClosesIt() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let row = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.hasSheet)

      #expect(board.press(try #require(lastButton(board, "삭제"))))
      await board.settle(1.2)
      #expect(!board.hasSheet)
      #expect(board.find(role: button, label: "운영체제 복습", under: "고른 날") == nil)
    }

    /// 상세가 떠 있으면 시트 위의 시트는 없다: 위 막대의 아이콘도, "새 할 일"도 다른 시트를 올리지 못한다.
    @Test func noOtherSheetOpensOverTheDetail() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let row = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.contains(label: detail))

      #expect(board.press(try #require(board.find(role: button, label: "카테고리"))))
      #expect(board.press(try #require(board.find(role: button, label: "루틴"))))
      #expect(board.press(try #require(board.find(role: button, label: "새 할 일"))))
      await board.settle()
      #expect(board.contains(label: detail))
      #expect(board.find(role: "AXHeading", label: "카테고리") == nil)
      #expect(board.find(role: "AXHeading", label: "루틴") == nil)
      #expect(board.find(role: "AXHeading", label: "빠른 메모") == nil)
    }

    /// 관리 모달이 떠 있으면 행을 눌러도 상세는 열리지 않는다.
    @Test func rowPressDoesNotOpenTheDetailWhileAModalIsUp() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(board.press(try #require(board.find(role: button, label: "카테고리"))))
      await board.settle()
      #expect(board.find(role: "AXHeading", label: "카테고리") != nil)

      let row = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      _ = board.press(row)
      await board.settle()
      #expect(!board.contains(label: detail))
      #expect(board.find(role: "AXHeading", label: "카테고리") != nil)
    }

    /// 밀린 일은 창 폭과 상관없이 오늘 칸 안에 그려진다(좁은 창과 넓은 창 모두).
    @Test(arguments: [CGSize(width: 1280, height: 800), CGSize(width: 1512, height: 950)])
    func pickedOverdueRowPressOpensTheDetail(size: CGSize) async throws {
      let board = try await AXBoard.open(size: size)
      defer { board.close() }
      let row = try #require(board.find(role: button, label: "전공 책 4장 요약", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.hasSheet)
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

    /// 좁은 창은 오늘 · 곁 칸. 처음엔 읽을거리 쪽이 보이고 채용 칸은 없다. 스위치 단추 "읽을거리"도 같은 이름이라 칸은 역할로 가른다.
    @Test func compactWindowShowsOnlyTheAside() async throws {
      let board = try await AXBoard.open(size: CGSize(width: 1280, height: 800))
      defer { board.close() }
      #expect(board.count(role: "AXGroup", label: "읽을거리") == 1)
      #expect(!board.contains(role: "AXGroup", label: "채용공고"))
      #expect(try #require(board.find(role: button, label: "읽을거리")).isSelected)
      #expect(!(try #require(board.find(role: button, label: "채용")).isSelected))
    }

    /// 넓은 창에서 할 일을 골라도 칸 구성은 그대로다: 상세는 시트로 뜨고 읽을거리와 채용은 시트 뒤에 남는다.
    @Test func detailSheetKeepsTheReadingAndJobsColumnsInAWideWindow() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let row = try #require(board.find(role: button, label: "운영체제 복습", under: "고른 날"))
      #expect(board.press(row))
      await board.settle()
      #expect(board.hasSheet)
      #expect(board.contains(label: detail))
      #expect(board.contains(label: "읽을거리"))
      #expect(board.contains(label: "채용공고"))
    }

    // MARK: 읽을거리 카드

    /// 읽을거리를 다 받아 둔 보드(가짜 가져오기). `serve`가 false면 아무 주소도 답하지 않아 모든 카드가 실패한다.
    private func openReadingBoard(
      serve: Bool = true, size: CGSize = CGSize(width: 1512, height: 950)
    ) async throws -> (board: AXBoard, fetcher: FakeFeedFetcher) {
      let fetcher = FakeFeedFetcher()
      if serve { await serveReadingFeeds(fetcher) }
      let board = try await AXBoard.open(size: size, feeds: testFeedDependencies(fetcher: fetcher))
      return (board, fetcher)
    }

    private func newsRow(_ board: AXBoard, titled title: String) -> AXNode? {
      board.nodes.first { $0.role == button && $0.label.hasPrefix(title) }
    }

    /// 카드 머리: 이름(머리글)과, 보조기술이 읽는 단추 이름("해커뉴스 새로 고침" 같은 꼴).
    @Test func readingCardsNameTheirHeadersAndButtons() async throws {
      let (board, _) = try await openReadingBoard()
      defer { board.close() }
      for name in ["Hacker News", "GeekNews", "매일메일"] { #expect(board.find(role: "AXHeading", label: name) != nil) }
      for name in ["해커뉴스", "긱뉴스", "매일메일"] {
        #expect(board.find(role: button, label: "\(name) 새로 고침") != nil)
      }
      for name in ["해커뉴스", "긱뉴스"] { #expect(board.find(role: button, label: "\(name) 열기") != nil) }
      #expect(board.find(role: button, label: "원문 열기", under: "매일메일") != nil)
    }

    /// 글을 누르면 그 글의 주소가 열린다. 안내 말은 "제목, 작은 글" 꼴이다.
    @Test func pressingANewsRowOpensItsURL() async throws {
      let (board, _) = try await openReadingBoard()
      defer { board.close() }
      let hn = try #require(newsRow(board, titled: "예시 글 101"))
      #expect(hn.label.contains(", "))
      #expect(board.press(hn))
      let geek = try #require(newsRow(board, titled: "예시 소식 9001"))
      #expect(board.press(geek))
      await board.settle(0.3)
      #expect(board.openedURLs.map(\.absoluteString) == ["https://example.com/hn/101", "https://news.hada.io/topic?id=9001"])
    }

    /// 머리의 "열기"는 사이트 첫 화면을 연다.
    @Test func cardOpenButtonsOpenTheSiteHome() async throws {
      let (board, _) = try await openReadingBoard()
      defer { board.close() }
      #expect(board.press(try #require(board.find(role: button, label: "해커뉴스 열기"))))
      #expect(board.press(try #require(board.find(role: button, label: "긱뉴스 열기"))))
      await board.settle(0.3)
      #expect(board.openedURLs.map(\.absoluteString) == ["https://news.ycombinator.com/", "https://news.hada.io/"])
    }

    /// 매일메일 스위치: 누른 쪽이 선택 상태가 되고 모델의 갈래가 바뀐다.
    @Test func maeilSwitchChangesTheTrack() async throws {
      let (board, fetcher) = try await openReadingBoard()
      defer { board.close() }
      #expect(board.screens.feeds.maeil.track == .backend)
      #expect(try #require(board.find(role: button, label: "백엔드", under: "매일메일")).isSelected)
      #expect(!(try #require(board.find(role: button, label: "프론트엔드", under: "매일메일")).isSelected))

      let before = await fetcher.requestCount(for: MaeilTrack.frontend.tocURL)
      #expect(board.press(try #require(board.find(role: button, label: "프론트엔드", under: "매일메일"))))
      await board.settle()
      #expect(board.screens.feeds.maeil.track == .frontend)
      #expect(try #require(board.find(role: button, label: "프론트엔드", under: "매일메일")).isSelected)
      #expect(!(try #require(board.find(role: button, label: "백엔드", under: "매일메일")).isSelected))
      #expect(await fetcher.requestCount(for: MaeilTrack.frontend.tocURL) == before + 1)
    }

    /// "답 보기"를 누르면 답이 카드 안에 펼쳐지고 단추 이름이 "답 접기"로 바뀐다. 다시 누르면 접힌다.
    @Test func maeilAnswerExpandsInsideTheCard() async throws {
      let (board, _) = try await openReadingBoard()
      defer { board.close() }
      #expect(!hasText(board, "예시 답변 문단입니다."))
      #expect(board.press(try #require(board.find(role: button, label: "답 보기", under: "매일메일"))))
      await board.settle(0.3)
      #expect(hasText(board, "예시 답변 문단입니다."))
      let collapse = try #require(board.find(role: button, label: "답 접기", under: "매일메일"))
      #expect(board.press(collapse))
      await board.settle(0.3)
      #expect(!hasText(board, "예시 답변 문단입니다."))
    }

    /// 가장 작은 창(카드 높이가 가장 낮다)에서도 펼친 답이 카드 안에 들어가는지 그림으로 남긴다. 검사는 펼쳐졌는지만 한다.
    @Test(arguments: [CGSize(width: 1000, height: 700), CGSize(width: 1512, height: 950)])
    func maeilAnswerIsDrawnInsideTheCard(size: CGSize) async throws {
      let (board, _) = try await openReadingBoard(size: size)
      defer { board.close() }
      #expect(board.press(try #require(board.find(role: button, label: "답 보기", under: "매일메일"))))
      await board.settle(0.3)
      #expect(hasText(board, "예시 답변 문단입니다."))
      #expect(BoardRenderer.fileSize(try board.snapshot(name: "reading-answer-\(Int(size.width))")) > 0)
    }

    /// 매일메일 "원문 열기"는 오늘 질문의 원문 쪽을 연다.
    @Test func maeilOpenSourceOpensTheQuestionPage() async throws {
      let (board, _) = try await openReadingBoard()
      defer { board.close() }
      let maeil = board.screens.feeds.maeil
      let question = try #require(maeil.question)
      #expect(board.press(try #require(board.find(role: button, label: "원문 열기", under: "매일메일"))))
      await board.settle(0.3)
      #expect(board.openedURLs == [maeil.track.sourcePageURL(number: question.number)])
    }

    /// 가져오기가 실패하면 카드에 안내와 "다시 시도"가 뜨고, 누르면 같은 주소로 요청을 다시 보낸다.
    @Test func retryInAFailedCardSendsTheRequestAgain() async throws {
      let (board, fetcher) = try await openReadingBoard(serve: false)
      defer { board.close() }
      #expect(hasText(board, "가져오지 못했어요"))
      let retry = try #require(board.find(role: button, label: "긱뉴스 다시 시도"))
      let before = await fetcher.requestCount(for: GeekNewsFeed.frontPageURL)
      let others = await fetcher.requestCount(for: HackerNewsFeed.topStoriesURL)
      #expect(board.press(retry))
      await board.settle()
      #expect(await fetcher.requestCount(for: GeekNewsFeed.frontPageURL) == before + 1)
      #expect(await fetcher.requestCount(for: HackerNewsFeed.topStoriesURL) == others)
    }

    // MARK: 채용 칸과 곁 칸 스위치

    /// 사람인 키(가짜)를 넣고 공고 아홉 건을 준비한 보드. `key`가 nil이면 키 없는 보드다. 사람인 요청 수는 `fetcher`로 센다.
    private func openJobsBoard(
      key: String? = fakeSaraminKey, size: CGSize = CGSize(width: 1512, height: 950)
    ) async throws -> (board: AXBoard, fetcher: FakeFeedFetcher) {
      let fetcher = FakeFeedFetcher()
      await serveReadingFeeds(fetcher)
      await serveSaramin(fetcher)
      let store = InMemoryAPIKeyStore()
      if let key { await store.save(key) }
      let board = try await AXBoard.open(
        size: size, feeds: testFeedDependencies(fetcher: fetcher, keyStore: store))
      return (board, fetcher)
    }

    private func jobRow(_ board: AXBoard, company: String) -> AXNode? {
      board.nodes.first { $0.role == button && $0.label.hasPrefix("\(company), ") }
    }

    /// 머리와 묶음 머리글, 새로 고침, 공고 줄("회사, 제목, 딱지, 마감"), 아래 줄(자소설닷컴 열기, 사람인 제공).
    @Test func jobsColumnNamesItsPartsAndRows() async throws {
      let (board, _) = try await openJobsBoard()
      defer { board.close() }
      #expect(board.find(role: "AXHeading", label: "채용공고") != nil)
      #expect(hasText(board, "최근 3일 · IT"))
      #expect(board.find(role: button, label: "채용공고 새로 고침") != nil)
      for group in ["오늘 시작", "어제", "그제"] { #expect(board.find(role: "AXHeading", label: group) != nil) }
      let row = try #require(jobRow(board, company: "예시기업 1"))
      #expect(row.label.hasPrefix("예시기업 1, 예시 공고 1, 예시직무 1, 신입·경력, "))
      #expect(row.label.hasSuffix("D-9"))
      // 딱지가 없으면 회사, 제목, 마감만 읽힌다.
      let bare = try #require(jobRow(board, company: "예시기업 8"))
      #expect(bare.label.split(separator: ",").count == 3)
      #expect(board.find(role: button, label: "자소설닷컴 열기") != nil)
      #expect(hasText(board, "사람인 제공"))
    }

    /// 공고 줄을 누르면 그 공고의 주소가 열린다.
    @Test func pressingAJobRowOpensItsURL() async throws {
      let (board, _) = try await openJobsBoard()
      defer { board.close() }
      let posting = try #require(
        board.screens.feeds.jobs.groups.flatMap(\.postings).first { $0.company == "예시기업 3" })
      #expect(board.press(try #require(jobRow(board, company: "예시기업 3"))))
      await board.settle(0.3)
      #expect(board.openedURLs == [posting.url])
      #expect(posting.url.host == "example.com")
    }

    /// "자소설닷컴 열기"는 브라우저로 열 뿐이다: 자소설닷컴에 요청을 보내지 않고, 사람인 요청도 늘지 않는다.
    @Test func jasoseolButtonOnlyOpensTheSite() async throws {
      let (board, fetcher) = try await openJobsBoard()
      defer { board.close() }
      let before = await fetcher.requests.count
      #expect(board.press(try #require(board.find(role: button, label: "자소설닷컴 열기"))))
      await board.settle(0.3)
      #expect(board.openedURLs.map(\.absoluteString) == ["https://jasoseol.com/"])
      #expect(await fetcher.requests.count == before)
      #expect(await fetcher.requests.allSatisfy { $0.url?.host != "jasoseol.com" })
    }

    /// 키가 없어도 자소설닷컴 단추는 같고, 칸은 안내와 "설정 열기"를 보인다. 사람인 제공 표시는 목록이 있을 때만이다.
    @Test func noKeyJobsColumnStillOpensJasoseolAndOffersSettings() async throws {
      let (board, fetcher) = try await openJobsBoard(key: nil)
      defer { board.close() }
      #expect(board.screens.feeds.jobs.status == .noKey)
      #expect(hasText(board, "사람인 키를 넣으면 공고가 보여요"))
      #expect(!hasText(board, "사람인 제공"))
      #expect(await fetcher.requestCount(for: SaraminAPI.endpoint) == 0)
      #expect(board.find(role: button, label: "채용공고 새로 고침") == nil)
      let before = await fetcher.requests.count
      #expect(board.press(try #require(board.find(role: button, label: "자소설닷컴 열기"))))
      await board.settle(0.3)
      #expect(board.openedURLs == [JobsColumnText.jasoseolURL])
      #expect(await fetcher.requests.count == before)
    }

    /// "설정 열기"를 누르면 설정 모달이 시트로 뜬다(채용공고 키 칸이 보인다). 보드는 시트 뒤에 그대로 있다.
    @Test func openSettingsButtonShowsTheSettingsScreen() async throws {
      let (board, _) = try await openJobsBoard(key: nil)
      defer { board.close() }
      #expect(!board.contains(label: "사람인 키 저장"))
      #expect(!board.hasSheet)
      #expect(board.contains(role: "AXGroup", label: "채용공고"))
      #expect(board.press(try #require(board.find(role: button, label: "설정 열기"))))
      await board.settle()
      #expect(board.hasSheet)
      // 예전에는 설정이 보드를 갈아 끼웠다(채용 칸이 사라졌다). 이제는 시트 뒤에 보드가 그대로 있다.
      #expect(board.contains(role: "AXGroup", label: "채용공고"))
      #expect(board.find(role: "AXHeading", label: "설정") != nil)
      #expect(board.find(role: "AXHeading", label: "서버") != nil)
      #expect(board.find(role: button, label: "사람인 키 저장") != nil)
    }

    /// 한도에 걸리면 안내만 보이고 다시 시도는 없다. 저장해 둔 공고가 있으면 목록과 사람인 제공이 그대로다.
    @Test func quotaExceededShowsNoRetryAndKeepsTheSavedList() async throws {
      let (board, fetcher) = try await openJobsBoard()
      defer { board.close() }
      await fetcher.reply(SaraminAPI.endpoint, data: FeedFixtures.saraminError(code: 4))
      await board.screens.feeds.jobs.refresh(now: feedNow)
      await board.settle()
      #expect(board.screens.feeds.jobs.status == .quotaExceeded)
      #expect(hasText(board, "오늘 요청 한도를 다 썼어요. 저장해 둔 목록이에요."))
      #expect(board.find(role: button, label: "채용공고 다시 시도") == nil)
      #expect(jobRow(board, company: "예시기업 1") != nil)
      #expect(hasText(board, "사람인 제공"))
    }

    /// 곁 칸 스위치: 누른 쪽이 선택되고 그 칸이 들어서며, 고른 쪽이 설정 묶음에 남는다. 다시 읽을거리로 돌아온다.
    @Test func asideSwitchChangesTheColumnAndRemembersIt() async throws {
      let (board, _) = try await openJobsBoard(size: CGSize(width: 1280, height: 800))
      defer { board.close() }
      #expect(board.screens.defaults.string(forKey: AsideSide.storageKey) == nil)
      #expect(board.press(try #require(board.find(role: button, label: "채용"))))
      await board.settle()
      #expect(board.contains(role: "AXGroup", label: "채용공고"))
      #expect(!board.contains(role: "AXGroup", label: "읽을거리"))
      #expect(try #require(board.find(role: button, label: "채용")).isSelected)
      #expect(!(try #require(board.find(role: button, label: "읽을거리")).isSelected))
      #expect(board.screens.defaults.string(forKey: AsideSide.storageKey) == "jobs")
      #expect(jobRow(board, company: "예시기업 1") != nil)

      #expect(board.press(try #require(board.find(role: button, label: "읽을거리"))))
      await board.settle()
      #expect(board.contains(role: "AXGroup", label: "읽을거리"))
      #expect(!board.contains(role: "AXGroup", label: "채용공고"))
      #expect(board.screens.defaults.string(forKey: AsideSide.storageKey) == "reading")
    }

    // MARK: 관리 모달(위 막대 아이콘이 여는 시트)

    /// 맨 마지막 일치(시트의 것). 위 막대의 같은 이름 아이콘보다 시트 안의 요소를 가리킬 때 쓴다(시트는 보드 뒤에 읽힌다).
    private func lastButton(_ board: AXBoard, _ label: String) -> AXNode? {
      board.nodes.last { $0.role == button && $0.label == label }
    }

    /// 위 막대의 카테고리 아이콘이 모달 시트를 연다. 머리에 제목·추가·닫기가 있다. 다른 아이콘을 눌러도 시트는 하나다.
    @Test func topBarIconOpensTheCategoriesModal() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(!board.hasSheet)
      #expect(board.find(role: "AXHeading", label: "카테고리") == nil)
      #expect(board.press(try #require(board.find(role: button, label: "카테고리"))))
      await board.settle()
      #expect(board.hasSheet)
      #expect(board.find(role: "AXHeading", label: "카테고리") != nil)
      #expect(board.find(role: button, label: "카테고리 추가") != nil)
      #expect(board.find(role: button, label: "닫기") != nil)

      // 시트 위의 시트는 없다: 다른 아이콘도, 빠른 메모도 올라오지 않는다.
      #expect(board.press(try #require(board.find(role: button, label: "루틴"))))
      #expect(board.press(try #require(board.find(role: button, label: "새 할 일"))))
      await board.settle()
      #expect(board.find(role: "AXHeading", label: "카테고리") != nil)
      #expect(board.find(role: "AXHeading", label: "루틴") == nil)
      #expect(board.find(role: "AXHeading", label: "빠른 메모") == nil)
    }

    /// 양성 대조군: 모달이 없으면 "새 할 일"은 빠른 메모 시트를 연다(위 검사의 "올라오지 않는다"가 탐침 탓이 아니다).
    @Test func newTodoOpensTheQuickMemoWhenNoModalIsUp() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(board.press(try #require(board.find(role: button, label: "새 할 일"))))
      await board.settle()
      #expect(board.hasSheet)
      #expect(board.find(role: "AXHeading", label: "빠른 메모") != nil)
    }

    /// 닫기 아이콘이 모달을 닫는다.
    @Test func closeButtonDismissesTheModal() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(board.press(try #require(board.find(role: button, label: "루틴"))))
      await board.settle()
      #expect(board.hasSheet)
      #expect(board.find(role: "AXHeading", label: "루틴") != nil)
      #expect(board.press(try #require(board.find(role: button, label: "닫기"))))
      await board.settle(1.2)
      #expect(!board.hasSheet)
    }

    /// 헤더의 추가 단추가 같은 모달 안에서 빈 편집 화면을 연다(머리가 "‹ 카테고리 · 카테고리 추가 · 저장"으로 바뀌고 닫기는 없다).
    /// 저장은 이름이 비어 있어 꺼져 있다. "‹ 카테고리"를 누르면 저장 없이 목록으로 돌아온다.
    @Test func addButtonOpensABlankEditScreenAndBackReturnsToTheList() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      let before = board.screens.manage.categories.count
      #expect(board.press(try #require(board.find(role: button, label: "카테고리"))))
      await board.settle()
      #expect(board.press(try #require(lastButton(board, "카테고리 추가"))))
      await board.settle()

      #expect(board.hasSheet)
      #expect(board.find(role: "AXHeading", label: "카테고리 추가") != nil)
      #expect(board.find(role: button, label: "닫기") == nil)
      let save = try #require(lastButton(board, "저장"))
      #expect(!board.press(save))

      #expect(board.press(try #require(lastButton(board, "카테고리"))))
      await board.settle()
      #expect(board.find(role: "AXHeading", label: "카테고리 추가") == nil)
      #expect(board.find(role: "AXHeading", label: "카테고리") != nil)
      #expect(board.find(role: button, label: "닫기") != nil)
      #expect(board.screens.manage.categories.count == before)
    }

    /// 줄을 누르면 그 항목의 편집 화면이 열리고("카테고리 편집"), 저장하면 값을 바꾸지 않은 채 목록으로 돌아온다.
    @Test func tappingARowOpensEditAndSaveReturnsToTheList() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }
      #expect(board.press(try #require(board.find(role: button, label: "카테고리"))))
      await board.settle()
      let first = try #require(board.screens.manage.categories.first)
      let row = try #require(board.nodes.last { $0.role == button && $0.label.contains(first.name) })
      #expect(board.press(row))
      await board.settle()
      #expect(board.find(role: "AXHeading", label: "카테고리 편집") != nil)
      #expect(board.find(role: button, label: "닫기") == nil)

      let save = try #require(lastButton(board, "저장"))
      #expect(board.press(save))
      await board.settle()
      #expect(board.find(role: "AXHeading", label: "카테고리 편집") == nil)
      #expect(board.find(role: "AXHeading", label: "카테고리") != nil)
      #expect(board.screens.manage.categories.first { $0.id == first.id }?.name == first.name)
    }

    /// 편집 화면 맨 아래의 삭제 단추: 기존 항목에만 있고(새 항목에는 없다), 눌러도 확인 전에는 지워지지 않는다. 카테고리와 루틴이 같다.
    @Test func editScreenHasADeleteButtonOnlyForExistingItems() async throws {
      let board = try await AXBoard.open()
      defer { board.close() }

      // 카테고리: 새 항목에는 없다.
      #expect(board.press(try #require(board.find(role: button, label: "카테고리"))))
      await board.settle()
      #expect(board.press(try #require(lastButton(board, "카테고리 추가"))))
      await board.settle()
      #expect(board.find(role: "AXHeading", label: "카테고리 추가") != nil)
      #expect(lastButton(board, "삭제") == nil)
      #expect(board.press(try #require(lastButton(board, "카테고리"))))
      await board.settle()

      // 카테고리: 기존 항목에는 있고, 눌러도 확인 전에는 그대로다. 편집 화면에 남는다.
      let category = try #require(board.screens.manage.categories.first)
      let row = try #require(board.nodes.last { $0.role == button && $0.label.contains(category.name) })
      #expect(board.press(row))
      await board.settle()
      #expect(board.find(role: "AXHeading", label: "카테고리 편집") != nil)
      #expect(board.press(try #require(lastButton(board, "삭제"))))
      await board.settle()
      #expect(board.screens.manage.categories.contains { $0.id == category.id })
      #expect(board.find(role: "AXHeading", label: "카테고리 편집") != nil)

      // 루틴도 같다.
      #expect(board.press(try #require(lastButton(board, "카테고리"))))
      await board.settle()
      #expect(board.press(try #require(lastButton(board, "닫기"))))
      await board.settle(1.2)
      #expect(board.press(try #require(board.find(role: button, label: "루틴"))))
      await board.settle()
      #expect(board.press(try #require(lastButton(board, "루틴 추가"))))
      await board.settle()
      #expect(board.find(role: "AXHeading", label: "루틴 추가") != nil)
      #expect(lastButton(board, "삭제") == nil)
      #expect(board.press(try #require(lastButton(board, "루틴"))))
      await board.settle()
      let routine = try #require(board.screens.manage.routines.first)
      let routineRow = try #require(board.nodes.last { $0.role == button && $0.label.contains(routine.title) })
      #expect(board.press(routineRow))
      await board.settle()
      #expect(board.find(role: "AXHeading", label: "루틴 편집") != nil)
      #expect(board.press(try #require(lastButton(board, "삭제"))))
      await board.settle()
      #expect(board.screens.manage.routines.contains { $0.id == routine.id })
      #expect(board.find(role: "AXHeading", label: "루틴 편집") != nil)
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
