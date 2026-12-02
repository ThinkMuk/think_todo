import Foundation
import Testing
import ThinkTodoCore

@testable import ThinkTodo

/// 채용 칸의 글과 상태별 모양(화면 없이).
@Suite struct JobsColumnTextTests {
  private let allStatuses: [JobsModel.Status] = [
    .noKey, .badKey, .quotaExceeded, .loading, .loaded, .staleFailed, .failed, .empty,
  ]

  private func posting(jobCode: String? = nil, experience: String? = nil) -> JobPosting {
    JobPosting(
      id: "1", company: "예시기업", title: "예시 공고", jobCode: jobCode, experience: experience,
      opensAt: Date(timeIntervalSince1970: 1_796_000_000), closing: .always,
      url: URL(string: "https://example.com/jobs/1")!)
  }

  // MARK: 안내 글

  @Test func keyAndQuotaAndEmptyTexts() {
    #expect(JobsColumnText.message(for: .noKey) == "사람인 키를 넣으면 공고가 보여요")
    #expect(JobsColumnText.message(for: .badKey) == "사람인 키가 맞지 않아요")
    #expect(JobsColumnText.message(for: .quotaExceeded) == "오늘 요청 한도를 다 썼어요")
    #expect(JobsColumnText.message(for: .empty) == "최근 3일 사이에 시작한 공고가 없어요")
  }

  @Test func failureTextsAreTheReadingCardTexts() {
    #expect(JobsColumnText.message(for: .failed) == FeedCardText.message(for: .failed, empty: ""))
    #expect(JobsColumnText.banner(for: .staleFailed) == FeedCardText.message(for: .staleFailed, empty: ""))
  }

  @Test func listStatesHaveNoMessageOnlyText() {
    for status in [JobsModel.Status.loading, .loaded, .staleFailed] {
      #expect(JobsColumnText.message(for: status) == nil)
    }
  }

  @Test func bannerOnlyForStaleAndQuota() {
    #expect(JobsColumnText.banner(for: .staleFailed) != nil)
    #expect(JobsColumnText.banner(for: .quotaExceeded)?.hasPrefix("오늘 요청 한도를 다 썼어요") == true)
    for status in [JobsModel.Status.noKey, .badKey, .loading, .loaded, .failed, .empty] {
      #expect(JobsColumnText.banner(for: status) == nil)
    }
  }

  // MARK: 모양

  @Test func bodyPerStatus() {
    #expect(JobsColumnText.body(for: .loading, hasGroups: false) == .placeholder)
    #expect(JobsColumnText.body(for: .loaded, hasGroups: true) == .list)
    #expect(JobsColumnText.body(for: .staleFailed, hasGroups: true) == .list)
    #expect(JobsColumnText.body(for: .failed, hasGroups: false) == .messageOnly)
    #expect(JobsColumnText.body(for: .empty, hasGroups: false) == .messageOnly)
    #expect(JobsColumnText.body(for: .noKey, hasGroups: false) == .messageOnly)
    #expect(JobsColumnText.body(for: .badKey, hasGroups: false) == .messageOnly)
  }

  /// 한도에 걸렸을 때: 저장해 둔 묶음이 있으면 목록과 안내 줄, 없으면 안내 한 줄뿐.
  @Test func quotaShowsTheListOnlyWhenGroupsRemain() {
    #expect(JobsColumnText.body(for: .quotaExceeded, hasGroups: true) == .list)
    #expect(JobsColumnText.body(for: .quotaExceeded, hasGroups: false) == .messageOnly)
  }

  @Test func actionPerStatus() {
    #expect(JobsColumnText.action(for: .noKey) == .openSettings)
    #expect(JobsColumnText.action(for: .badKey) == .openSettings)
    #expect(JobsColumnText.action(for: .failed) == .retry)
    #expect(JobsColumnText.action(for: .staleFailed) == .retry)
    for status in [JobsModel.Status.quotaExceeded, .empty, .loading, .loaded] {
      #expect(JobsColumnText.action(for: status) == .none)
    }
  }

  @Test func refreshIconHiddenWhenItCannotHelp() {
    for status in [JobsModel.Status.noKey, .badKey, .quotaExceeded] {
      #expect(!JobsColumnText.offersRefresh(status))
    }
    for status in [JobsModel.Status.loading, .loaded, .staleFailed, .failed, .empty] {
      #expect(JobsColumnText.offersRefresh(status))
    }
  }

  @Test func providerShownOnlyWithTheList() {
    #expect(JobsColumnText.showsProvider(.list))
    #expect(!JobsColumnText.showsProvider(.messageOnly))
    #expect(!JobsColumnText.showsProvider(.placeholder))
  }

  /// 모든 상태가 빠짐없이 한 가지 모양과 한 가지 단추를 가진다(새 상태가 생기면 이 테스트가 컴파일에서 막힌다).
  @Test func everyStatusHasABody() {
    for status in allStatuses {
      _ = JobsColumnText.body(for: status, hasGroups: false)
      _ = JobsColumnText.action(for: status)
    }
  }

  // MARK: 공고 줄

  @Test func tagsAreJobCodeThenExperienceAndSkipMissingOnes() {
    #expect(JobsColumnText.tags(posting(jobCode: "예시직무", experience: "경력 무관")) == ["예시직무", "경력 무관"])
    #expect(JobsColumnText.tags(posting(jobCode: "예시직무")) == ["예시직무"])
    #expect(JobsColumnText.tags(posting(experience: "신입")) == ["신입"])
    #expect(JobsColumnText.tags(posting(jobCode: "", experience: "")).isEmpty)
    #expect(JobsColumnText.tags(posting()).isEmpty)
  }

  @Test func rowLabelListsCompanyTitleTagsAndClosing() {
    let label = JobsColumnText.rowLabel(posting(jobCode: "예시직무", experience: "신입"), closing: "D-5")
    #expect(label == "예시기업, 예시 공고, 예시직무, 신입, D-5")
    #expect(JobsColumnText.rowLabel(posting(), closing: "상시") == "예시기업, 예시 공고, 상시")
  }

  // MARK: 자소설닷컴

  @Test func jasoseolIsAFixedAddress() {
    #expect(JobsColumnText.jasoseolURL.absoluteString == "https://jasoseol.com/")
    #expect(FeedLink.openable(JobsColumnText.jasoseolURL) != nil)
  }

  // MARK: 곁 칸

  @Test func asideSideTitlesAndStorage() {
    #expect(AsideSide.reading.title == "읽을거리")
    #expect(AsideSide.jobs.title == "채용")
    #expect(AsideSide(rawValue: AsideSide.reading.rawValue) == .reading)
    #expect(AsideSide(rawValue: "없는 값") == nil)
    #expect(AsideSide.allCases == [.reading, .jobs])
  }
}
