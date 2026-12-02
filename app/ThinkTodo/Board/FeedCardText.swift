import Foundation
import ThinkTodoCore

/// 읽을거리 카드 머리와 상태에 쓰는 글자를 화면 없이 만든다(채용 칸의 실패 글도 같은 글을 쓴다).
enum FeedCardText {
  // MARK: 뉴스 카드 머리

  /// 머리에 보이는 이름. 사이트 이름 그대로다.
  static func name(_ source: NewsFeedModel.Source) -> String {
    switch source {
    case .hackerNews: "Hacker News"
    case .geekNews: "GeekNews"
    }
  }

  /// 보조기술이 단추 이름 앞에 붙이는 한글 이름("해커뉴스 새로 고침").
  static func spokenName(_ source: NewsFeedModel.Source) -> String {
    switch source {
    case .hackerNews: "해커뉴스"
    case .geekNews: "긱뉴스"
    }
  }

  /// 머리의 "열기"가 여는 사이트 첫 화면.
  static func homeURL(_ source: NewsFeedModel.Source) -> URL {
    switch source {
    case .hackerNews: URL(string: "https://news.ycombinator.com/")!
    case .geekNews: URL(string: "https://news.hada.io/")!
    }
  }

  /// 이름 옆 작은 글. 보여 줄 때가 있으면 그때("10분 전"), 아직 받는 중이면 "불러오는 중", 둘 다 아니면 비운다.
  static func fetched(at date: Date?, status: FeedStatus, now: Date) -> String {
    if let date { return FeedText.ago(date, now: now) }
    return status == .loading ? "불러오는 중" : ""
  }

  // MARK: 상태

  /// 카드 본문이 그려지는 모양.
  enum Body: Equatable {
    case placeholder  // 흐린 줄 세 개
    case list  // 목록(저장해 둔 목록이면 위에 안내 줄이 붙는다)
    case messageOnly  // 안내 한 줄만
  }

  static func body(for status: FeedStatus) -> Body {
    switch status {
    case .loading: .placeholder
    case .loaded, .staleFailed: .list
    case .failed, .empty: .messageOnly
    }
  }

  static let retryTitle = "다시 시도"

  static func offersRetry(_ status: FeedStatus) -> Bool {
    status == .failed || status == .staleFailed
  }

  /// 상태에 붙는 안내 글. 목록만 있거나 받는 중이면 없다. `empty`는 빈 목록일 때의 글이다.
  static func message(for status: FeedStatus, empty: String) -> String? {
    switch status {
    case .staleFailed: "새로 가져오지 못했어요"
    case .failed: "가져오지 못했어요"
    case .empty: empty
    case .loading, .loaded: nil
    }
  }

  static let emptyNews = "가져온 글이 없어요"
  static let emptyMaeil = "오늘의 질문이 없어요"

  // MARK: 매일메일 카드

  static let maeilName = "매일메일"
  static let openSource = "원문 열기"

  /// 질문 위의 작은 강조 글.
  static func maeilKicker(_ track: MaeilTrack) -> String { "\(track.label) · 오늘의 질문" }

  static func answerToggle(isOpen: Bool) -> String { isOpen ? "답 접기" : "답 보기" }
}
