import Foundation
import Testing

@testable import ThinkTodo

@Suite struct FeedStateTests {
  private let fetchedAt = Date(timeIntervalSince1970: 1_796_000_000)

  @Test func nothingYetIsLoading() {
    #expect(FeedState<[Int]>().status == .loading)
  }

  @Test func loadingWithoutValueIsLoading() {
    #expect(FeedState<[Int]>(isLoading: true).status == .loading)
  }

  @Test func failureWithoutValueIsFailed() {
    #expect(FeedState<[Int]>(refreshFailed: true).status == .failed)
  }

  @Test func retryingAfterFailureWithoutValueIsLoadingAgain() {
    #expect(FeedState<[Int]>(isLoading: true, refreshFailed: true).status == .loading)
  }

  @Test func valueIsLoadedAndStaysLoadedWhileRefreshing() {
    #expect(FeedState(value: [1, 2], fetchedAt: fetchedAt).status == .loaded)
    #expect(FeedState(value: [1, 2], fetchedAt: fetchedAt, isLoading: true).status == .loaded)
  }

  @Test func valueWithFailureIsStaleFailed() {
    #expect(FeedState(value: [1], fetchedAt: fetchedAt, refreshFailed: true).status == .staleFailed)
  }

  @Test func emptyValueIsEmpty() {
    #expect(FeedState(value: [Int](), fetchedAt: fetchedAt).status == .empty)
  }

  @Test func emptyValueWithFailureHasNothingToShowSoFailed() {
    #expect(FeedState(value: [Int](), fetchedAt: fetchedAt, refreshFailed: true).status == .failed)
  }

  @Test func staleBoundaryIsStrictlyAfterTheInterval() {
    let state = FeedState(value: [1], fetchedAt: fetchedAt)
    #expect(!state.isStale(now: fetchedAt, after: 1800))
    #expect(!state.isStale(now: fetchedAt.addingTimeInterval(1800), after: 1800))
    #expect(state.isStale(now: fetchedAt.addingTimeInterval(1801), after: 1800))
  }

  @Test func neverFetchedIsStale() {
    #expect(FeedState<[Int]>().isStale(now: fetchedAt, after: 1800))
  }
}
