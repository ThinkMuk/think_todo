import Foundation
import ThinkTodoCore

/// 채용 칸에 보이는 글과 상태별 모양을 화면 없이 만든다. 실패 글은 읽을거리 카드와 같은 글(`FeedCardText`)을 쓴다.
enum JobsColumnText {
  static let name = "채용공고"
  /// 이름 옆 작은 글. 받은 때가 아니라 보여 주는 범위를 늘 알린다.
  static let subtitle = "최근 3일 · IT"
  static let openSettings = "설정 열기"
  static let provider = "사람인 제공"
  static let opensInBrowser = "브라우저에서 엽니다"

  /// 자소설닷컴은 앱이 요청하지 않는다. 눌렀을 때 브라우저로 열 주소일 뿐이다.
  static let jasoseolURL = URL(string: "https://jasoseol.com/")!
  static let jasoseolTitle = "자소설닷컴 열기"
  /// 접근성 이름. 화살표(↗)는 모양일 뿐이라 넣지 않는다.
  static let jasoseolName = "자소설닷컴 열기"

  // MARK: 상태

  /// 칸 본문이 그려지는 모양.
  enum Body: Equatable {
    case placeholder  // 흐린 줄 세 개
    case list  // 묶음 목록(안내 줄이 붙을 수 있다)
    case messageOnly  // 안내 한 줄만
  }

  /// 한도에 걸렸어도 저장해 둔 묶음이 남아 있으면 목록을 그대로 보인다. 키 문제(없음·틀림)는 목록을 숨긴다(모델이 묶음을 비운다).
  static func body(for status: JobsModel.Status, hasGroups: Bool) -> Body {
    switch status {
    case .loading: .placeholder
    case .loaded, .staleFailed: .list
    case .quotaExceeded: hasGroups ? .list : .messageOnly
    case .noKey, .badKey, .failed, .empty: .messageOnly
    }
  }

  /// 본문이 안내 한 줄뿐일 때의 글.
  static func message(for status: JobsModel.Status) -> String? {
    switch status {
    case .noKey: "사람인 키를 넣으면 공고가 보여요"
    case .badKey: "사람인 키가 맞지 않아요"
    case .quotaExceeded: "오늘 요청 한도를 다 썼어요"
    case .empty: "최근 3일 사이에 시작한 공고가 없어요"
    case .failed: FeedCardText.message(for: .failed, empty: "")
    case .staleFailed, .loading, .loaded: nil
    }
  }

  /// 목록 위에 붙는 안내 줄. 새로 못 받았거나 한도에 걸렸는데 저장해 둔 목록은 있을 때다.
  static func banner(for status: JobsModel.Status) -> String? {
    switch status {
    case .staleFailed: FeedCardText.message(for: .staleFailed, empty: "")
    case .quotaExceeded: "오늘 요청 한도를 다 썼어요. 저장해 둔 목록이에요."
    default: nil
    }
  }

  /// 안내 옆에 붙는 단추.
  enum Action: Equatable {
    case none
    case retry  // "다시 시도"
    case openSettings  // "설정 열기"
  }

  /// 키 문제는 설정으로, 받기 실패는 다시 시도로 이끈다. 한도(오늘은 안 된다)와 빈 목록은 단추가 없다.
  static func action(for status: JobsModel.Status) -> Action {
    switch status {
    case .noKey, .badKey: .openSettings
    case .failed, .staleFailed: .retry
    case .quotaExceeded, .empty, .loading, .loaded: .none
    }
  }

  /// 머리의 새로 고침 아이콘. 키가 없거나 틀렸거나 한도에 걸렸으면 눌러도 소용없어 두지 않는다.
  static func offersRefresh(_ status: JobsModel.Status) -> Bool {
    switch status {
    case .noKey, .badKey, .quotaExceeded: false
    case .loading, .loaded, .staleFailed, .failed, .empty: true
    }
  }

  /// "사람인 제공" 표시는 사람인 목록이 보일 때만 붙는다.
  static func showsProvider(_ body: Body) -> Bool { body == .list }

  // MARK: 공고 줄

  /// 줄의 딱지: 직무, 경력 순. 없거나 비면 뺀다.
  static func tags(_ posting: JobPosting) -> [String] {
    [posting.jobCode, posting.experience].compactMap { text in
      guard let text, !text.isEmpty else { return nil }
      return text
    }
  }

  /// 줄 단추의 접근성 이름: "회사, 제목, 딱지…, 마감".
  static func rowLabel(_ posting: JobPosting, closing: String) -> String {
    ([posting.company, posting.title] + tags(posting) + [closing]).joined(separator: ", ")
  }
}

/// 곁 칸(좁은 창의 오른쪽 칸)이 보이는 쪽. 고른 쪽은 설정 묶음에 기억한다.
enum AsideSide: String, CaseIterable, Identifiable {
  case reading
  case jobs

  var id: String { rawValue }

  static let storageKey = "mac.aside.side"

  var title: String {
    switch self {
    case .reading: "읽을거리"
    case .jobs: "채용"
    }
  }
}
