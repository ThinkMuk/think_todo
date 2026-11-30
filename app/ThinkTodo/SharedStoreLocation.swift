import Foundation
import Security

/// 저장소 파일과 설정(`UserDefaults`)이 놓이는 곳. 위젯(A5)도 같은 값을 쓴다.
/// 앱 그룹 컨테이너를 얻을 수 있으면 그 안, 아니면 Application Support 아래 대체 경로다.
enum SharedStoreLocation {
  static let appGroupID = "group.com.thinkmuk.thinktodo"
  static let fileName = "ThinkTodo.store"

  /// 앱 그룹 컨테이너 폴더. 쓸 수 없으면 nil.
  /// macOS의 `containerURL(forSecurityApplicationGroupIdentifier:)`는 entitlement가 없어도 경로를 돌려주므로
  /// (관찰: `~/Library/Group Containers/<id>`), nil 검사로는 쓸 수 있는지 가릴 수 없다. 서명된 entitlement를 직접 본다.
  static let groupContainerURL: URL? = {
    #if os(macOS)
      guard hasAppGroupEntitlement else { return nil }
    #endif
    return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
  }()

  #if os(macOS)
    private static var hasAppGroupEntitlement: Bool {
      guard let task = SecTaskCreateFromSelf(nil),
        let value = SecTaskCopyValueForEntitlement(task, "com.apple.security.application-groups" as CFString, nil),
        let groups = value as? [String]
      else { return false }
      return groups.contains(appGroupID)
    }
  #endif

  /// 저장소 파일 경로.
  static let url: URL = {
    if let groupContainerURL {
      return groupContainerURL.appending(path: fileName)
    }
    return fallbackDirectory.appending(path: fileName)
  }()

  /// 앱 그룹 suite, 앱 그룹을 못 쓰면 standard.
  static var userDefaults: UserDefaults {
    if groupContainerURL != nil, let suite = UserDefaults(suiteName: appGroupID) {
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
