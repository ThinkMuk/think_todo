import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 읽을거리 카드 머리와 상태 글. 화면 없이 표로 확인한다(설계 6.3절).
@Suite struct FeedCardTextTests {
  // MARK: 이름

  @Test func sourceNamesShowTheSiteAndReadAloudInKorean() {
    #expect(FeedCardText.name(.hackerNews) == "Hacker News")
    #expect(FeedCardText.name(.geekNews) == "GeekNews")
    #expect(FeedCardText.spokenName(.hackerNews) == "해커뉴스")
    #expect(FeedCardText.spokenName(.geekNews) == "긱뉴스")
  }

  /// "열기"는 그 사이트 첫 화면을 연다.
  @Test func openButtonGoesToTheSiteHomePage() {
    #expect(FeedCardText.homeURL(.hackerNews) == URL(string: "https://news.ycombinator.com/"))
    #expect(FeedCardText.homeURL(.geekNews) == URL(string: "https://news.hada.io/"))
    #expect(FeedLink.openable(FeedCardText.homeURL(.hackerNews)) != nil)
    #expect(FeedLink.openable(FeedCardText.homeURL(.geekNews)) != nil)
  }

  // MARK: 머리의 가져온 때

  @Test func headerTimeFollowsTheStatus() {
    let tenMinutesAgo = feedNow.addingTimeInterval(-600)
    #expect(FeedCardText.fetched(at: tenMinutesAgo, status: .loaded, now: feedNow) == "10분 전")
    #expect(FeedCardText.fetched(at: tenMinutesAgo, status: .staleFailed, now: feedNow) == "10분 전")
    #expect(FeedCardText.fetched(at: nil, status: .loading, now: feedNow) == "불러오는 중")
    // 못 가져왔고 저장해 둔 것도 없으면 때를 적지 않는다.
    #expect(FeedCardText.fetched(at: nil, status: .failed, now: feedNow) == "")
    #expect(FeedCardText.fetched(at: nil, status: .empty, now: feedNow) == "")
    // 저장해 둔 목록을 보이며 새로 받는 중이어도 때는 저장해 둔 것의 때다.
    #expect(FeedCardText.fetched(at: tenMinutesAgo, status: .loading, now: feedNow) == "10분 전")
  }

  // MARK: 상태 글

  @Test func failureTextsMatchTheDesign() {
    #expect(FeedCardText.message(for: .failed, empty: "비었어요") == "가져오지 못했어요")
    #expect(FeedCardText.message(for: .staleFailed, empty: "비었어요") == "새로 가져오지 못했어요")
    #expect(FeedCardText.message(for: .empty, empty: "비었어요") == "비었어요")
    #expect(FeedCardText.message(for: .loading, empty: "비었어요") == nil)
    #expect(FeedCardText.message(for: .loaded, empty: "비었어요") == nil)
  }

  @Test func retryIsOfferedOnlyAfterAFailure() {
    #expect(FeedCardText.retryTitle == "다시 시도")
    #expect(FeedCardText.offersRetry(.failed))
    #expect(FeedCardText.offersRetry(.staleFailed))
    #expect(!FeedCardText.offersRetry(.loading))
    #expect(!FeedCardText.offersRetry(.loaded))
    #expect(!FeedCardText.offersRetry(.empty))
  }

  /// 목록은 저장해 둔 것까지 보이고, 안내만 보이는 것은 실패(저장본 없음)와 빈 목록, 흐린 줄은 불러오는 중이다.
  @Test func bodyShapeFollowsTheStatus() {
    #expect(FeedCardText.body(for: .loading) == .placeholder)
    #expect(FeedCardText.body(for: .loaded) == .list)
    #expect(FeedCardText.body(for: .staleFailed) == .list)
    #expect(FeedCardText.body(for: .failed) == .messageOnly)
    #expect(FeedCardText.body(for: .empty) == .messageOnly)
  }

  @Test func emptyTextsNameWhatIsMissing() {
    #expect(FeedCardText.emptyNews == "가져온 글이 없어요")
    #expect(FeedCardText.emptyMaeil == "오늘의 질문이 없어요")
  }

  // MARK: 매일메일

  @Test func maeilLabelsAndButtons() {
    #expect(FeedCardText.maeilName == "매일메일")
    #expect(FeedCardText.maeilKicker(.backend) == "백엔드 · 오늘의 질문")
    #expect(FeedCardText.maeilKicker(.frontend) == "프론트엔드 · 오늘의 질문")
    #expect(FeedCardText.answerToggle(isOpen: false) == "답 보기")
    #expect(FeedCardText.answerToggle(isOpen: true) == "답 접기")
    #expect(FeedCardText.openSource == "원문 열기")
  }
}
