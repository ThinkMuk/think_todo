import Foundation
import Testing

@testable import ThinkTodo

/// 맥의 앱 그룹 ID 판정을 고정한다. 불변식: 팀이 없는(ad-hoc) 맥 빌드는 그룹을 쓰지 않고 지금처럼 대체 경로를 쓴다.
@Suite struct SharedStoreLocationTests {
  private let team = "ABCDE12345"
  private let groupID = "ABCDE12345.com.thinkmuk.thinktodo"

  @Test func teamPrefixedGroupInEntitlementsIsUsed() {
    #expect(SharedStoreLocation.macGroupID(entitledGroups: [groupID], teamID: team) == groupID)
    // 다른 그룹이 함께 있어도 찾는다.
    #expect(
      SharedStoreLocation.macGroupID(entitledGroups: ["group.other", groupID], teamID: team) == groupID)
  }

  @Test func noTeamMeansNoGroup() {
    // ad-hoc 서명: 서명에 팀이 없다. entitlement가 `.com.…`으로 풀려 있어도 쓰지 않는다.
    #expect(SharedStoreLocation.macGroupID(entitledGroups: [".com.thinkmuk.thinktodo"], teamID: nil) == nil)
    #expect(SharedStoreLocation.macGroupID(entitledGroups: [groupID], teamID: nil) == nil)
  }

  @Test func emptyTeamMeansNoGroup() {
    #expect(SharedStoreLocation.macGroupID(entitledGroups: [".com.thinkmuk.thinktodo"], teamID: "") == nil)
    #expect(SharedStoreLocation.macGroupID(entitledGroups: [groupID], teamID: "") == nil)
  }

  @Test func groupOfAnotherTeamIsNotUsed() {
    #expect(
      SharedStoreLocation.macGroupID(entitledGroups: ["ZZZZZZZZZZ.com.thinkmuk.thinktodo"], teamID: team) == nil)
  }

  @Test func emptyPrefixGroupIsNotUsedEvenWithATeam() {
    // 빌드에 팀이 없어 entitlement가 `.com.…`으로 풀렸는데 서명 팀만 있는 경우(어긋난 상태)도 쓰지 않는다.
    #expect(SharedStoreLocation.macGroupID(entitledGroups: [".com.thinkmuk.thinktodo"], teamID: team) == nil)
  }

  @Test func iOSStyleGroupIsNotUsedOnMac() {
    #expect(SharedStoreLocation.macGroupID(entitledGroups: ["group.com.thinkmuk.thinktodo"], teamID: team) == nil)
  }

  @Test func noEntitledGroupsMeansNoGroup() {
    #expect(SharedStoreLocation.macGroupID(entitledGroups: [], teamID: team) == nil)
  }

  /// 이 줄이 바뀌면 이미 올려 둔 iOS 앱 그룹이 달라진다.
  @Test func iOSGroupIDIsUnchanged() {
    #expect(SharedStoreLocation.iOSGroupID == "group.com.thinkmuk.thinktodo")
  }

  /// 옛 위치는 Application Support 아래 `ThinkTodo/ThinkTodo.store`다(맥 이전 코드가 읽는다).
  @Test func legacyStoreLivesInApplicationSupport() {
    let url = SharedStoreLocation.legacyStoreURL
    #expect(url.lastPathComponent == "ThinkTodo.store")
    #expect(url.deletingLastPathComponent().lastPathComponent == "ThinkTodo")
  }

  #if os(macOS)
    /// 테스트 호스트는 팀 없이 ad-hoc으로 서명되어 뜨므로 그룹을 쓰지 않고 옛 위치 그대로다.
    /// 위의 순수 판정 시험은 "팀이 없으면 그룹 ID가 없다"만 고정한다. 그룹 ID가 없을 때 `usesGroupContainer`와 `url`이 옛 위치로 이어지는
    /// 연결은 여기서만 본다. 팀이 있는 서명으로 돌리면 이 불변식이 적용되지 않으니, 조용히 통과하지 않고 건너뛴 것으로 결과에 남긴다.
    @Test(.enabled(if: SharedStoreLocation.signingTeamID == nil, "팀 서명으로 돌리는 호스트에는 ad-hoc 불변식이 적용되지 않는다"))
    func adHocMacBuildKeepsFallbackLocation() {
      #expect(SharedStoreLocation.appGroupID == nil)
      #expect(SharedStoreLocation.usesGroupContainer == false)
      #expect(SharedStoreLocation.url == SharedStoreLocation.legacyStoreURL)
    }
  #endif
}
