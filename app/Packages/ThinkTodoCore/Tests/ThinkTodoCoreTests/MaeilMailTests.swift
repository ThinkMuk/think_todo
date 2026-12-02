import Foundation
import Testing

@testable import ThinkTodoCore

// 고정 자료는 목차·본문과 같은 꼴로 지어낸 글이다(매일메일 원문이 아니다).
private func question(_ number: Int, _ title: String? = nil) -> MaeilQuestion {
  MaeilQuestion(number: number, title: title ?? "예시 질문 \(number)")
}

private func day(_ text: String) -> CalendarDate { CalendarDate(text)! }

@Suite struct MaeilTrackTests {
  @Test func addressesFollowTheRepositoryLayout() {
    let raw = "https://raw.githubusercontent.com/maeil-mail/maeil-mail-contents/main"
    let page = "https://github.com/maeil-mail/maeil-mail-contents/blob/main"
    #expect(MaeilTrack.backend.tocURL.absoluteString == "\(raw)/backend/toc.md")
    #expect(MaeilTrack.frontend.tocURL.absoluteString == "\(raw)/frontend/toc.md")
    #expect(MaeilTrack.backend.contentURL(number: 12).absoluteString == "\(raw)/backend/contents/be-12.md")
    #expect(MaeilTrack.frontend.contentURL(number: 7).absoluteString == "\(raw)/frontend/contents/fe-7.md")
    #expect(MaeilTrack.backend.sourcePageURL(number: 12).absoluteString == "\(page)/backend/contents/be-12.md")
    #expect(MaeilTrack.frontend.sourcePageURL(number: 7).absoluteString == "\(page)/frontend/contents/fe-7.md")
  }

  @Test func labelsAndStoredNames() throws {
    #expect(MaeilTrack.backend.label == "백엔드")
    #expect(MaeilTrack.frontend.label == "프론트엔드")
    #expect(MaeilTrack.allCases == [.backend, .frontend])
    #expect(MaeilTrack(rawValue: "backend") == .backend)
    #expect(MaeilTrack(rawValue: "frontend") == .frontend)
    let data = try JSONEncoder().encode(MaeilTrack.frontend)
    #expect(String(decoding: data, as: UTF8.self) == "\"frontend\"")
  }
}

@Suite struct MaeilTOCTests {
  private let toc = """
    # 백엔드 목차

    소개 문장입니다. [안내](https://example.com/guide.html) 는 질문이 아니다.

    - [예시 질문 하나는 무엇인가요?](contents/be-1.md)
    - [예시 질문 둘 [가상]은 어떻게 하나요?](contents/be-2.md)
    * [`예시` 코드 질문 (괄호) 셋?](./contents/be-4.md)
    1. [예시 질문 다섯](https://example.com/x/contents/be-5.md)
      - [들여쓴 질문 여섯](contents/be-6.md)
    [글머리표 없는 일곱](contents/be-7.md)
    - [번호 없는 링크](https://example.com/page.html)
    - [중복 질문](contents/be-1.md)
    - [번호 아닌 파일](contents/be-x.md)
    - [빈 제목 자리]()
    - [ ](contents/be-8.md)
    """

  @Test func readsMarkdownLinksToNumberedFiles() {
    let questions = MaeilMail.parseTOC(toc, track: .backend)
    #expect(
      questions == [
        question(1, "예시 질문 하나는 무엇인가요?"),
        question(2, "예시 질문 둘 [가상]은 어떻게 하나요?"),
        question(4, "예시 코드 질문 (괄호) 셋?"),
        question(5, "예시 질문 다섯"),
        question(6, "들여쓴 질문 여섯"),
        question(7, "글머리표 없는 일곱"),
      ])
  }

  @Test func keepsTheOrderOfTheFile() {
    let text = "- [셋째](contents/be-3.md)\n- [첫째](contents/be-1.md)\n- [둘째](contents/be-2.md)"
    #expect(MaeilMail.parseTOC(text, track: .backend).map(\.number) == [3, 1, 2])
  }

  @Test func prefersTheTracksOwnFilePrefix() {
    let text = "- [백엔드 하나](contents/be-1.md)\n- [프론트 아홉](contents/fe-9.md)\n- [백엔드 둘](contents/be-2.md)"
    #expect(MaeilMail.parseTOC(text, track: .backend).map(\.number) == [1, 2])
    #expect(MaeilMail.parseTOC(text, track: .frontend).map(\.number) == [9])
  }

  @Test func fallsBackToTheOtherPrefixWhenTheTrackHasNone() {
    // 프론트엔드 목차 형식은 확인하지 못했다. 접두어가 다르게 와도 비지 않는다.
    let text = "- [첫째](contents/be-1.md)\n- [둘째](contents/be-2.md)"
    #expect(MaeilMail.parseTOC(text, track: .frontend).map(\.number) == [1, 2])
  }

  @Test func emptyOrLinkFreeTextIsEmpty() {
    #expect(MaeilMail.parseTOC("", track: .backend).isEmpty)
    #expect(MaeilMail.parseTOC("# 제목만 있다\n\n그냥 글", track: .frontend).isEmpty)
  }

  @Test func handlesWindowsLineEndings() {
    let text = "- [첫째](contents/be-1.md)\r\n- [둘째](contents/be-2.md)\r\n"
    #expect(MaeilMail.parseTOC(text, track: .backend) == [question(1, "첫째"), question(2, "둘째")])
  }
}

@Suite struct MaeilTodayTests {
  @Test func picksByPositionNotByFileNumber() {
    // 번호가 비어도(3 없음) 없는 파일을 가리키지 않는다. 기준일 2026-01-01이 첫 번째 차례다.
    let questions = [question(1), question(2), question(4)]
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2026-01-01")) == question(1))
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2026-01-02")) == question(2))
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2026-01-03")) == question(4))
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2026-01-04")) == question(1))
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2026-01-06")) == question(4))
  }

  @Test func countsDaysFromTheBaseDateAcrossAYear() {
    // 2026-12-02는 기준일에서 335일째. 152개면 335 mod 152 = 31, 곧 32번째 항목.
    let questions = (1...152).map { question($0) }
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2026-12-02"))?.number == 32)
    // 2027-01-01은 365일째. 365 mod 152 = 61, 62번째 항목.
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2027-01-01"))?.number == 62)
  }

  @Test func dayBeforeTheBaseDateIsSafe() {
    let questions = [question(1), question(2), question(4)]
    // -1 → 마지막 항목, -2 → 가운데, -3 → 처음
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2025-12-31")) == question(4))
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2025-12-30")) == question(2))
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2025-12-29")) == question(1))
    // 731일 전(2024-01-01): -731 = -244 × 3 + 1 → 두 번째 항목
    #expect(MaeilMail.todaysQuestion(in: questions, on: day("2024-01-01")) == question(2))
  }

  @Test func emptyListHasNoQuestionAndOneQuestionAlwaysRepeats() {
    #expect(MaeilMail.todaysQuestion(in: [], on: day("2026-12-02")) == nil)
    let only = [question(9)]
    #expect(MaeilMail.todaysQuestion(in: only, on: day("2026-12-02")) == question(9))
    #expect(MaeilMail.todaysQuestion(in: only, on: day("2020-02-29")) == question(9))
  }

  @Test func sameDayGivesTheSameQuestion() {
    let questions = (1...5).map { question($0) }
    let first = MaeilMail.todaysQuestion(in: questions, on: day("2026-12-02"))
    #expect(first == MaeilMail.todaysQuestion(in: questions, on: day("2026-12-02")))
    #expect(first != MaeilMail.todaysQuestion(in: questions, on: day("2026-12-03")))
  }
}

@Suite struct MaeilBodyTests {
  @Test func readsHeadingsParagraphsListsAndCode() {
    let markdown = """
      ## 예시 소제목

      첫 문단 줄 하나
      첫 문단 줄 둘 **강조** 와 `코드` 그리고 [링크 글](https://example.com/a) 입니다.

      - 항목 하나
      - 항목 **둘**
        - 중첩 항목
      - 항목 셋

      1. 첫째
      2. 둘째
      3) 셋째

      ```swift
      let x = 1

      print(x)
      ```

      ### 작은 머리글

      마지막 문단
      """
    #expect(
      MaeilMail.parseBody(markdown) == [
        .heading(level: 2, text: "예시 소제목"),
        .paragraph("첫 문단 줄 하나 첫 문단 줄 둘 강조 와 코드 그리고 링크 글 입니다."),
        .list(ordered: false, items: ["항목 하나", "항목 둘", "중첩 항목", "항목 셋"]),
        .list(ordered: true, items: ["첫째", "둘째", "셋째"]),
        .code("let x = 1\n\nprint(x)"),
        .heading(level: 3, text: "작은 머리글"),
        .paragraph("마지막 문단"),
      ])
  }

  @Test func codeBlocksKeepTheirTextAsIs() {
    let markdown = """
      앞 문단
      ```
      **굵게** `그대로` [링크](x)
          들여쓰기 유지
      ## 머리글 아님
      ```
      ~~~js
      const a = 1;
      ~~~
      ````
      ```
      안쪽 펜스
      ```
      ````
      """
    #expect(
      MaeilMail.parseBody(markdown) == [
        .paragraph("앞 문단"),
        .code("**굵게** `그대로` [링크](x)\n    들여쓰기 유지\n## 머리글 아님"),
        .code("const a = 1;"),
        .code("```\n안쪽 펜스\n```"),
      ])
  }

  @Test func unterminatedFenceTakesTheRest() {
    #expect(
      MaeilMail.parseBody("문단\n\n```\nlet a = 1\nlet b = 2")
        == [.paragraph("문단"), .code("let a = 1\nlet b = 2")])
  }

  @Test func inlineMarkupKeepsOnlyTheText() {
    let cases: [(String, String)] = [
      ("**굵게** 와 보통", "굵게 와 보통"),
      ("`**코드 안 별표**` 는 그대로", "**코드 안 별표** 는 그대로"),
      ("``안에 ` 백틱`` 이다", "안에 ` 백틱 이다"),
      ("[**굵은** 링크 글](https://example.com/a?b=(1))", "굵은 링크 글"),
      ("그림 ![대체 글](https://example.com/a.png) 은 뺀다", "그림  은 뺀다"),
      ("2 ** 3 은 짝이 없다", "2 ** 3 은 짝이 없다"),
      ("닫히지 않은 [대괄호 와 `백틱", "닫히지 않은 [대괄호 와 `백틱"),
      ("\\*별표\\* 이스케이프", "*별표* 이스케이프"),
      ("[대괄호만] 있다", "[대괄호만] 있다"),
    ]
    for (source, expected) in cases {
      #expect(MaeilMail.parseBody(source) == [.paragraph(expected)], "\(source)")
    }
  }

  @Test func dropsTablesImagesHtmlAndRules() {
    let markdown = """
      앞 문단

      | 이름 | 뜻 |
      | --- | --- |
      | 가 | 나 |

      ![그림만 있는 줄](https://example.com/a.png)

      <img src="https://example.com/a.png" />
      <br>

      ---
      ***
      * * *

      뒤 문단
      """
    #expect(MaeilMail.parseBody(markdown) == [.paragraph("앞 문단"), .paragraph("뒤 문단")])
  }

  @Test func blockquoteBecomesParagraphText() {
    #expect(MaeilMail.parseBody("> 인용 한 줄\n> 인용 두 줄") == [.paragraph("인용 한 줄 인용 두 줄")])
  }

  @Test func headingRules() {
    #expect(MaeilMail.parseBody("# 하나") == [.heading(level: 1, text: "하나")])
    #expect(MaeilMail.parseBody("###### 여섯") == [.heading(level: 6, text: "여섯")])
    #expect(MaeilMail.parseBody("## 닫는 표시 ##") == [.heading(level: 2, text: "닫는 표시")])
    #expect(MaeilMail.parseBody("## `코드` **머리글**") == [.heading(level: 2, text: "코드 머리글")])
    // 머리글이 아닌 것: 7단계, 띄어쓰기 없음, 글자 없음
    #expect(MaeilMail.parseBody("####### 일곱") == [.paragraph("####### 일곱")])
    #expect(MaeilMail.parseBody("#태그") == [.paragraph("#태그")])
    #expect(MaeilMail.parseBody("##").isEmpty)
  }

  @Test func listRules() {
    // 별표·더하기·하이픈은 모두 글머리표 한 종류, 이어지는 줄은 항목에 붙고, 빈 줄을 건너도 같은 목록
    let markdown = """
      * 별표 하나
        이어지는 줄
      + 더하기 둘

      - 하이픈 셋

      **굵게로 시작하는 문단**
      """
    #expect(
      MaeilMail.parseBody(markdown) == [
        .list(ordered: false, items: ["별표 하나 이어지는 줄", "더하기 둘", "하이픈 셋"]),
        .paragraph("굵게로 시작하는 문단"),
      ])
    // 빈 줄만 있고 같은 종류가 이어지면 한 목록
    #expect(
      MaeilMail.parseBody("- 하나\n\n- 둘\n\n- 셋")
        == [.list(ordered: false, items: ["하나", "둘", "셋"])])
    // 종류가 바뀌면 새 목록, 중첩은 바깥 목록에 평평하게 들어간다
    #expect(
      MaeilMail.parseBody("1. 첫째\n   - 안쪽 가\n   - 안쪽 나\n2. 둘째\n- 바깥 글머리")
        == [
          .list(ordered: true, items: ["첫째", "안쪽 가", "안쪽 나", "둘째"]),
          .list(ordered: false, items: ["바깥 글머리"]),
        ])
  }

  @Test func blocksSplitWithoutBlankLines() {
    let markdown = "문단 하나\n- 목록 하나\n## 머리글\n문단 둘\n```\n코드\n```\n문단 셋"
    #expect(
      MaeilMail.parseBody(markdown) == [
        .paragraph("문단 하나"),
        .list(ordered: false, items: ["목록 하나"]),
        .heading(level: 2, text: "머리글"),
        .paragraph("문단 둘"),
        .code("코드"),
        .paragraph("문단 셋"),
      ])
  }

  @Test func emptyAndLineEndings() {
    #expect(MaeilMail.parseBody("").isEmpty)
    #expect(MaeilMail.parseBody("  \n\n \t\n").isEmpty)
    #expect(
      MaeilMail.parseBody("## 제목\r\n\r\n문단 줄 하나\r\n문단 줄 둘\r\n")
        == [.heading(level: 2, text: "제목"), .paragraph("문단 줄 하나 문단 줄 둘")])
  }

  @Test func blocksRoundTripThroughJSON() throws {
    let blocks: [MaeilBlock] = [
      .heading(level: 2, text: "예시"), .paragraph("문단"), .list(ordered: true, items: ["가", "나"]), .code("let a = 1"),
    ]
    let data = try JSONEncoder().encode(blocks)
    #expect(try JSONDecoder().decode([MaeilBlock].self, from: data) == blocks)
    let question = MaeilQuestion(number: 3, title: "예시 질문 3")
    #expect(try JSONDecoder().decode(MaeilQuestion.self, from: JSONEncoder().encode(question)) == question)
  }
}
