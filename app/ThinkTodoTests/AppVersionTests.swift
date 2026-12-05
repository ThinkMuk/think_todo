import Testing

@testable import ThinkTodo

/// 설정 화면의 버전 줄: Info.plist 딕셔너리에서 "버전 0.2.0 (2)"를 만들고, 값이 없으면 생략하는 규칙.
@Suite struct AppVersionTests {
  private let versionKey = "CFBundleShortVersionString"
  private let buildKey = "CFBundleVersion"

  @Test func joinsVersionAndBuild() {
    #expect(AppVersion.label(from: [versionKey: "0.2.0", buildKey: "2"]) == "버전 0.2.0 (2)")
  }

  @Test func omitsBuildWhenMissing() {
    #expect(AppVersion.label(from: [versionKey: "0.2.0"]) == "버전 0.2.0")
  }

  @Test func omitsBuildWhenBlank() {
    #expect(AppVersion.label(from: [versionKey: "0.2.0", buildKey: ""]) == "버전 0.2.0")
    #expect(AppVersion.label(from: [versionKey: "0.2.0", buildKey: "  "]) == "버전 0.2.0")
  }

  @Test func omitsLineWhenVersionMissing() {
    #expect(AppVersion.label(from: [buildKey: "2"]) == nil)
    #expect(AppVersion.label(from: [:]) == nil)
    #expect(AppVersion.label(from: nil) == nil)
  }

  @Test func omitsLineWhenVersionBlank() {
    #expect(AppVersion.label(from: [versionKey: "", buildKey: "2"]) == nil)
    #expect(AppVersion.label(from: [versionKey: " \n", buildKey: "2"]) == nil)
  }

  @Test func ignoresValuesThatAreNotStrings() {
    #expect(AppVersion.label(from: [versionKey: 2, buildKey: "2"]) == nil)
    #expect(AppVersion.label(from: [versionKey: "0.2.0", buildKey: 2]) == "버전 0.2.0")
  }

  @Test func trimsSurroundingWhitespace() {
    #expect(AppVersion.label(from: [versionKey: " 0.2.0 ", buildKey: "2\n"]) == "버전 0.2.0 (2)")
  }
}
