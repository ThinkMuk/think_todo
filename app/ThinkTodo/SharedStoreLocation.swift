import Foundation
import Security

/// 저장소 파일과 설정(`UserDefaults`)이 놓이는 곳. 위젯(A5)도 같은 값을 쓴다.
/// 앱 그룹 컨테이너를 얻을 수 있으면 그 안, 아니면 Application Support 아래 대체 경로다.
///
/// 앱 그룹 ID는 플랫폼마다 꼴이 다르다. iOS는 `group.com.thinkmuk.thinktodo`(프로비저닝 프로파일이 정한다).
/// 맥은 `<팀 ID>.com.thinkmuk.thinktodo`다: 프로파일 없이도 되고, 시스템이 접두사가 서명 팀과 같은지 본다.
/// 그래서 팀 없이 서명한(ad-hoc) 맥 빌드는 그룹을 쓰지 못하고 늘 대체 경로를 쓴다.
enum SharedStoreLocation {
  /// iOS의 앱 그룹 ID. 이미 올려 둔 앱이 쓰므로 바꾸지 않는다.
  static let iOSGroupID = "group.com.thinkmuk.thinktodo"
  /// 맥 그룹 ID에서 팀 ID 뒤에 오는 부분(`project.yml`의 맥 entitlements와 같은 값이어야 한다).
  static let macGroupSuffix = "com.thinkmuk.thinktodo"
  static let fileName = "ThinkTodo.store"

  /// 맥에서 쓸 앱 그룹 ID. 서명 팀이 있고 entitlement에 `<팀 ID>.com.thinkmuk.thinktodo`가 있을 때만 그 값이다.
  /// 팀이 없거나(ad-hoc) 비었거나, 다른 팀의 접두사거나, 접두사가 빈 값(`.com.…`, 팀 없이 빌드해 entitlement가 그렇게 풀린 경우)이면 nil.
  static func macGroupID(entitledGroups: [String], teamID: String?) -> String? {
    guard let teamID, !teamID.isEmpty else { return nil }
    let id = "\(teamID).\(macGroupSuffix)"
    return entitledGroups.contains(id) ? id : nil
  }

  /// 이 플랫폼에서 쓸 앱 그룹 ID. 쓸 수 없으면 nil(맥에서 팀 없이 서명했거나 entitlement가 없음).
  static let appGroupID: String? = {
    #if os(macOS)
      return macGroupID(entitledGroups: entitledGroups, teamID: signingTeamID)
    #else
      return iOSGroupID
    #endif
  }()

  /// 앱 그룹 컨테이너 폴더. 쓸 수 없으면 nil.
  /// macOS의 `containerURL(forSecurityApplicationGroupIdentifier:)`는 entitlement가 없어도 경로를 돌려주므로
  /// (관찰: `~/Library/Group Containers/<id>`), nil 검사로는 쓸 수 있는지 가릴 수 없다.
  /// 그래서 맥은 서명된 entitlement와 서명 팀을 직접 보고 정한 `appGroupID`가 있을 때만 묻는다.
  static let groupContainerURL: URL? = {
    guard let appGroupID else { return nil }
    return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
  }()

  /// 앱 그룹 컨테이너 안을 쓰는지. 아니면 `legacyStoreURL`(대체 경로)을 쓴다.
  static var usesGroupContainer: Bool { groupContainerURL != nil }

  #if os(macOS)
    /// 이 프로세스의 서명된 entitlement에 있는 앱 그룹 목록.
    private static var entitledGroups: [String] {
      guard let task = SecTaskCreateFromSelf(nil),
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil),
        let groups = value as? [String]
      else { return [] }
      return groups
    }

    /// 이 프로세스를 서명한 팀 ID. 팀 없이(ad-hoc) 서명했으면 nil.
    static var signingTeamID: String? {
      var code: SecCode?
      guard SecCodeCopySelf(SecCSFlags(), &code) == errSecSuccess, let code else { return nil }
      var staticCode: SecStaticCode?
      guard SecCodeCopyStaticCode(code, SecCSFlags(), &staticCode) == errSecSuccess, let staticCode else { return nil }
      var info: CFDictionary?
      guard
        SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
          == errSecSuccess,
        let dictionary = info as? [String: Any]
      else { return nil }
      return dictionary[kSecCodeInfoTeamIdentifier as String] as? String
    }
  #endif

  /// 저장소 파일 경로.
  static let url: URL = {
    if let groupContainerURL {
      return groupContainerURL.appending(path: fileName)
    }
    return legacyStoreURL
  }()

  /// 앱 그룹을 쓰기 전의 저장소 위치(`Application Support/ThinkTodo/ThinkTodo.store`). 대체 경로이자, 맥이 그룹으로 옮길 때의 원본이다.
  static var legacyStoreURL: URL {
    fallbackDirectory.appending(path: fileName)
  }

  /// 앱 그룹 suite, 앱 그룹을 못 쓰면 standard.
  static var userDefaults: UserDefaults {
    if let appGroupID, groupContainerURL != nil, let suite = UserDefaults(suiteName: appGroupID) {
      return suite
    }
    return .standard
  }

  private static var fallbackDirectory: URL {
    let base =
      (try? FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
      ?? FileManager.default.temporaryDirectory
    return base.appending(path: "ThinkTodo", directoryHint: .isDirectory)
  }
}
