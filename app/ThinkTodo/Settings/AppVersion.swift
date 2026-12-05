import Foundation

/// 설정 화면 맨 아래에 보이는 앱 버전 한 줄(예: "버전 0.2.0 (2)").
/// 값은 Info.plist의 `CFBundleShortVersionString`(버전)과 `CFBundleVersion`(빌드 번호)이고, 둘 다 `project.yml`의 `MARKETING_VERSION`·`CURRENT_PROJECT_VERSION`에서 온다.
enum AppVersion {
  /// 지금 실행 중인 앱의 버전 줄. 버전을 읽을 수 없으면 nil이다.
  static var current: String? { label(from: Bundle.main.infoDictionary) }

  /// Info.plist 딕셔너리에서 버전 줄을 만든다.
  /// 버전이 없거나 비었으면 줄 전체를 생략한다(nil): 빌드 번호만 덩그러니 보이면 무엇의 번호인지 알 수 없다.
  /// 빌드 번호만 없거나 비었으면 번호 없이 "버전 0.2.0"만 보인다.
  static func label(from info: [String: Any]?) -> String? {
    guard let version = text(info?["CFBundleShortVersionString"]) else { return nil }
    guard let build = text(info?["CFBundleVersion"]) else { return "버전 \(version)" }
    return "버전 \(version) (\(build))"
  }

  /// 문자열이 아니거나 공백뿐이면 nil. 빌드 설정이 풀리지 않아 `$(...)`이 그대로 남는 경우까지 걸러 내지는 않는다(그 값은 빌드가 틀린 것이다).
  private static func text(_ value: Any?) -> String? {
    guard let string = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty else {
      return nil
    }
    return string
  }
}
