import Foundation
import Testing

@testable import ThinkTodo

/// 시험이 지정한 경로에서만 일부러 실패하는 파일 관리자. 되돌리기와 지우기·이름 바꾸기 실패 갈래를 보고, 복사 순서를 적어 둔다.
private final class ScriptedFileManager: FileManager, @unchecked Sendable {
  struct Injected: Error {}

  var failCopyOf: Set<String> = []
  var failRemovalOf: Set<String> = []
  var failMoveOf: Set<String> = []
  /// `copyItem`이 받은 도착 이름들, 부른 순서대로.
  private(set) var copiedTo: [String] = []

  override func copyItem(at srcURL: URL, to dstURL: URL) throws {
    if failCopyOf.contains(srcURL.lastPathComponent) { throw Injected() }
    try super.copyItem(at: srcURL, to: dstURL)
    copiedTo.append(dstURL.lastPathComponent)
  }

  override func removeItem(at URL: URL) throws {
    if failRemovalOf.contains(URL.lastPathComponent) { throw Injected() }
    try super.removeItem(at: URL)
  }

  /// 원본 이름으로 고른다(`ThinkTodo.store.migrating` 등).
  override func moveItem(at srcURL: URL, to dstURL: URL) throws {
    if failMoveOf.contains(srcURL.lastPathComponent) { throw Injected() }
    try super.moveItem(at: srcURL, to: dstURL)
  }
}

/// `run`이 끊긴 자리마다 다음 실행이 만나는 디스크와 그룹 설정 묶음의 모양.
/// 설정 복사가 맨 앞이라 (a)~(c)는 설정이 이미 그룹에 있고, (d)는 본 파일이 붙은 뒤 표식·설정 없이 끊긴 상태다.
enum StateBeforeRun: String, CaseIterable, CustomTestStringConvertible, Sendable {
  /// 끊김 없음: 그룹에는 아무것도 없다.
  case fresh
  /// (a) 설정만 복사됐고 파일은 하나도 없다.
  case onlySettingsCopied
  /// (b) 곁파일 일부만 그룹에 있다(마지막 것은 쓰다 만 상태).
  case someCompanionsCopied
  /// (c) 곁파일 전부와 임시 이름의 본 파일(쓰다 만 상태)까지 있다.
  case companionsAndTemporaryCopied
  /// (d) 본 파일까지 이름이 바뀌었는데 표식도 설정도 없다.
  case renamedBeforeMarker

  var testDescription: String { rawValue }

  /// 본 파일이 이미 그룹에 있으면 저장소는 덮지 않는다.
  var expectedOutcome: LegacyStoreMigration.Outcome {
    self == .renamedBeforeMarker ? .groupStoreExists : .migrated
  }
}

/// 옛 위치(`legacy/`), 그룹(`group/`), 버리는 설정 묶음 둘. 끝나면 모두 지운다. 실제 저장소·설정에는 닿지 않는다.
private final class Fixture {
  /// 저장소가 디스크에 남기는 것: 본 파일, 로그(`-wal`), 공유 메모리(`-shm`), 부속 폴더(`.…_SUPPORT`).
  static let storeFiles: [(path: String, bytes: String)] = [
    ("ThinkTodo.store", "main"),
    ("ThinkTodo.store-wal", "wal"),
    ("ThinkTodo.store-shm", "shm"),
    (".ThinkTodo.store_SUPPORT/_EXTERNAL_DATA/blob", "blob"),
  ]

  let root: URL
  let legacyDir: URL
  let groupDir: URL
  let legacyDefaults: UserDefaults
  let groupDefaults: UserDefaults
  private let suiteNames: [String]

  var legacyStore: URL { legacyDir.appending(path: "ThinkTodo.store") }
  var groupStore: URL { groupDir.appending(path: "ThinkTodo.store") }

  init() throws {
    root = FileManager.default.temporaryDirectory.appending(path: "LegacyStoreMigrationTests-\(UUID().uuidString)")
    legacyDir = root.appending(path: "legacy")
    groupDir = root.appending(path: "group")
    try FileManager.default.createDirectory(at: legacyDir, withIntermediateDirectories: true)
    let names = ["LegacyMigrationLegacy-\(UUID().uuidString)", "LegacyMigrationGroup-\(UUID().uuidString)"]
    suiteNames = names
    legacyDefaults = try #require(UserDefaults(suiteName: names[0]))
    groupDefaults = try #require(UserDefaults(suiteName: names[1]))
  }

  deinit {
    try? FileManager.default.removeItem(at: root)
    legacyDefaults.removePersistentDomain(forName: suiteNames[0])
    groupDefaults.removePersistentDomain(forName: suiteNames[1])
  }

  /// 옛 위치에 저장소 한 벌을 만든다.
  func writeLegacyStore() throws { try write(Self.storeFiles, in: legacyDir) }

  /// 옛 설정 묶음에 앱 설정 셋을 쓴다.
  @MainActor func writeLegacySettings() {
    legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)
    legacyDefaults.set(true, forKey: MorningNotificationModel.enabledKey)
    legacyDefaults.set(7, forKey: MorningNotificationModel.hourKey)
  }

  /// `writeLegacySettings`의 값이 그룹 설정 묶음에 있는지 본다.
  @MainActor func expectGroupHasLegacySettings(sourceLocation: SourceLocation = #_sourceLocation) {
    #expect(
      groupDefaults.string(forKey: AppEnvironment.serverURLKey) == "http://127.0.0.1:8080",
      sourceLocation: sourceLocation)
    #expect(
      groupDefaults.object(forKey: MorningNotificationModel.enabledKey) as? Bool == true,
      sourceLocation: sourceLocation)
    #expect(
      groupDefaults.object(forKey: MorningNotificationModel.hourKey) as? Int == 7,
      sourceLocation: sourceLocation)
  }

  /// 끊긴 자리가 남기는 그룹 쪽 모양을 만든다.
  @MainActor func leave(_ state: StateBeforeRun) throws {
    switch state {
    case .fresh:
      break
    case .onlySettingsCopied:
      copyLegacySettingsToGroup()
    case .someCompanionsCopied:
      copyLegacySettingsToGroup()
      try write([Self.storeFiles[1], ("ThinkTodo.store-shm", "s")], in: groupDir)
    case .companionsAndTemporaryCopied:
      copyLegacySettingsToGroup()
      try write(Array(Self.storeFiles[1...]) + [("ThinkTodo.store.migrating", "ma")], in: groupDir)
    case .renamedBeforeMarker:
      try write(Self.storeFiles, in: groupDir)
    }
  }

  @MainActor private func copyLegacySettingsToGroup() {
    groupDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)
    groupDefaults.set(true, forKey: MorningNotificationModel.enabledKey)
    groupDefaults.set(7, forKey: MorningNotificationModel.hourKey)
  }

  func write(_ files: [(path: String, bytes: String)], in directory: URL) throws {
    for file in files {
      let url = directory.appending(path: file.path)
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(file.bytes.utf8).write(to: url)
    }
  }

  func bytes(of path: String, in directory: URL) -> String? {
    (try? Data(contentsOf: directory.appending(path: path))).flatMap { String(data: $0, encoding: .utf8) }
  }

  func exists(_ path: String, in directory: URL) -> Bool {
    FileManager.default.fileExists(atPath: directory.appending(path: path).path)
  }

  /// 그룹 폴더 바로 아래 이름들(폴더가 없으면 빈 목록).
  func groupEntries() -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: groupDir.path)) ?? []).sorted()
  }

  @MainActor func run(_ fileManager: FileManager = .default) throws -> LegacyStoreMigration.Outcome {
    try LegacyStoreMigration.run(
      from: legacyStore, to: groupStore, legacyDefaults: legacyDefaults, groupDefaults: groupDefaults,
      fileManager: fileManager)
  }
}

/// 맥이 앱 그룹을 처음 쓰게 될 때 옛 저장소와 설정이 안전하게 건너가는지 고정한다.
@MainActor @Suite struct LegacyStoreMigrationTests {
  /// 이전 뒤에도 옛 본 파일과 곁파일은 그대로 남는다(지우지 않는다). 표식이 있어 다시 읽히지 않는다.
  @Test func copiesTheStoreAndEveryCompanionAndLeavesTheOldFilesInPlace() throws {
    let f = try Fixture()
    try f.writeLegacyStore()

    #expect(try f.run() == .migrated)

    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.groupDir) == file.bytes, "그룹에 \(file.path)")
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)는 그대로 남는다")
    }
    #expect(!f.exists("ThinkTodo.store.migrating", in: f.groupDir), "임시 파일은 남지 않는다")
  }

  @Test func copiesAStoreThatHasNoCompanions() throws {
    let f = try Fixture()
    try f.write([Fixture.storeFiles[0]], in: f.legacyDir)

    #expect(try f.run() == .migrated)

    #expect(f.groupEntries() == ["ThinkTodo.store"])
    #expect(f.bytes(of: "ThinkTodo.store", in: f.legacyDir) == "main")
  }

  @Test func createsTheGroupDirectoryWhenMissing() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    #expect(!FileManager.default.fileExists(atPath: f.groupDir.path))

    #expect(try f.run() == .migrated)
    #expect(f.bytes(of: "ThinkTodo.store", in: f.groupDir) == "main")
  }

  @Test func copiesTheAppSettingsAndMarksTheMigration() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)
    f.legacyDefaults.set(true, forKey: MorningNotificationModel.enabledKey)
    f.legacyDefaults.set(7, forKey: MorningNotificationModel.hourKey)
    f.legacyDefaults.set(30, forKey: MorningNotificationModel.minuteKey)
    f.legacyDefaults.set("frontend", forKey: MaeilMailModel.trackDefaultsKey)
    f.legacyDefaults.set("jobs", forKey: AsideSide.storageKey)

    #expect(try f.run() == .migrated)

    #expect(f.groupDefaults.string(forKey: AppEnvironment.serverURLKey) == "http://127.0.0.1:8080")
    #expect(f.groupDefaults.object(forKey: MorningNotificationModel.enabledKey) as? Bool == true)
    #expect(f.groupDefaults.object(forKey: MorningNotificationModel.hourKey) as? Int == 7)
    #expect(f.groupDefaults.object(forKey: MorningNotificationModel.minuteKey) as? Int == 30)
    #expect(f.groupDefaults.string(forKey: MaeilMailModel.trackDefaultsKey) == "frontend")
    #expect(f.groupDefaults.string(forKey: AsideSide.storageKey) == "jobs")
    #expect(f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
  }

  @Test func copiesOnlyKeysThatWereSet() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)

    #expect(try f.run() == .migrated)

    #expect(f.groupDefaults.object(forKey: MorningNotificationModel.hourKey) == nil)
    #expect(f.groupDefaults.object(forKey: AsideSide.storageKey) == nil)
  }

  @Test func ignoresKeysTheAppDoesNotOwn() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.legacyDefaults.set("x", forKey: "someOtherKey")

    #expect(try f.run() == .migrated)

    #expect(f.groupDefaults.object(forKey: "someOtherKey") == nil)
  }

  @Test func leavesTheOldSettingsInPlace() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)

    #expect(try f.run() == .migrated)

    #expect(f.legacyDefaults.string(forKey: AppEnvironment.serverURLKey) == "http://127.0.0.1:8080")
  }

  @Test func doesNothingOnceMarked() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.groupDefaults.set(true, forKey: LegacyStoreMigration.markerKey)

    #expect(try f.run() == .alreadyMigrated)

    #expect(f.groupEntries().isEmpty)
    for file in Fixture.storeFiles { #expect(f.exists(file.path, in: f.legacyDir)) }
  }

  /// 두 번째 실행은 옛 파일이 그대로 남아 있어도 표식 때문에 아무것도 하지 않는다. 그 사이 그룹에서 바뀐 것을 덮지 않는다.
  @Test func runningTwiceMigratesOnce() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.writeLegacySettings()

    #expect(try f.run() == .migrated)
    try f.write([("ThinkTodo.store", "edited-in-group")], in: f.groupDir)
    f.groupDefaults.set("http://changed.example", forKey: AppEnvironment.serverURLKey)

    #expect(try f.run() == .alreadyMigrated)

    #expect(f.bytes(of: "ThinkTodo.store", in: f.groupDir) == "edited-in-group")
    #expect(f.groupDefaults.string(forKey: AppEnvironment.serverURLKey) == "http://changed.example")
    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)")
    }
  }

  @Test func doesNothingWithoutAnOldStore() throws {
    let f = try Fixture()
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)

    #expect(try f.run() == .nothingToMigrate)

    #expect(f.groupEntries().isEmpty)
    #expect(f.groupDefaults.object(forKey: AppEnvironment.serverURLKey) == nil)
    #expect(!f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
  }

  /// 그룹에 본 파일이 있으면 복사가 끝난 저장소다(본 파일은 맨 나중에 이름이 붙는다). 저장소는 덮지 않고, 곁파일도 옛 것도 그대로 둔다.
  /// 설정은 이미 채워졌어야 하는 자리라 채우고, 표식을 적어 다음부터 다시 읽지 않는다.
  @Test func neverOverwritesAStoreWhoseMainFileIsInTheGroupButStillCopiesSettingsAndMarks() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    try f.write([("ThinkTodo.store", "group-owned"), ("ThinkTodo.store-wal", "group-wal")], in: f.groupDir)
    f.writeLegacySettings()

    #expect(try f.run() == .groupStoreExists)

    #expect(f.bytes(of: "ThinkTodo.store", in: f.groupDir) == "group-owned")
    #expect(f.bytes(of: "ThinkTodo.store-wal", in: f.groupDir) == "group-wal")
    #expect(f.groupEntries() == ["ThinkTodo.store", "ThinkTodo.store-wal"], "그룹에 더하거나 지운 것이 없다")
    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)")
    }
    f.expectGroupHasLegacySettings()
    #expect(f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
    #expect(try f.run() == .alreadyMigrated)
  }

  /// 어느 자리에서 끊겨도 다음 실행이 끝에 이르면 할 일(그룹 저장소)과 설정이 모두 그룹에 있고 표식이 있다. 옛 파일은 그대로다.
  @Test(arguments: StateBeforeRun.allCases)
  func aRunAfterAnInterruptionLeavesTheStoreAndSettingsInTheGroup(state: StateBeforeRun) throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.writeLegacySettings()
    try f.leave(state)

    #expect(try f.run() == state.expectedOutcome)

    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.groupDir) == file.bytes, "그룹에 \(file.path)(옛 것과 같아야 한다)")
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)는 그대로 남는다")
    }
    #expect(!f.exists("ThinkTodo.store.migrating", in: f.groupDir), "임시 파일은 남지 않는다")
    f.expectGroupHasLegacySettings()
    #expect(f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
    #expect(try f.run() == .alreadyMigrated)
  }

  /// 그룹에서 사용자가 이미 바꾼 설정은 옛 값으로 덮지 않는다(끄기 같은 거짓 값도 값이다). 그룹에 없는 키만 옛 값으로 채운다.
  @Test(arguments: StateBeforeRun.allCases)
  func settingsAlreadyPresentInTheGroupAreNeverOverwritten(state: StateBeforeRun) throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.writeLegacySettings()
    f.legacyDefaults.set("jobs", forKey: AsideSide.storageKey)
    try f.leave(state)
    f.groupDefaults.set("http://changed.example", forKey: AppEnvironment.serverURLKey)
    f.groupDefaults.set(false, forKey: MorningNotificationModel.enabledKey)
    f.groupDefaults.removeObject(forKey: MorningNotificationModel.hourKey)
    f.groupDefaults.removeObject(forKey: AsideSide.storageKey)

    _ = try f.run()

    #expect(f.groupDefaults.string(forKey: AppEnvironment.serverURLKey) == "http://changed.example")
    #expect(f.groupDefaults.object(forKey: MorningNotificationModel.enabledKey) as? Bool == false)
    #expect(f.groupDefaults.object(forKey: MorningNotificationModel.hourKey) as? Int == 7, "없던 키는 옛 값으로 채운다")
    #expect(f.groupDefaults.string(forKey: AsideSide.storageKey) == "jobs", "없던 키는 옛 값으로 채운다")
    #expect(f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
  }

  /// 본 파일 없이 곁파일이나 임시 파일만 그룹에 있으면 끊긴 복사의 찌꺼기다. 지우고 다시 옮긴다(저장소로 보고 건너뛰면 영영 안 옮겨진다).
  @Test(arguments: [
    ["ThinkTodo.store-wal"],
    ["ThinkTodo.store-shm"],
    [".ThinkTodo.store_SUPPORT/_EXTERNAL_DATA/blob", ".ThinkTodo.store_SUPPORT/stale"],
    ["ThinkTodo.store.migrating"],
    [
      "ThinkTodo.store-wal", "ThinkTodo.store-shm", ".ThinkTodo.store_SUPPORT/_EXTERNAL_DATA/blob",
      ".ThinkTodo.store_SUPPORT/stale", "ThinkTodo.store.migrating",
    ],
  ])
  func leftoversWithoutTheMainFileAreClearedAndTheStoreIsMigratedAgain(leftovers: [String]) throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    try f.write(leftovers.map { ($0, "stale") }, in: f.groupDir)
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)

    #expect(try f.run() == .migrated)

    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.groupDir) == file.bytes, "그룹에 \(file.path)(옛 것과 같아야 한다)")
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)는 그대로 남는다")
    }
    #expect(!f.exists(".ThinkTodo.store_SUPPORT/stale", in: f.groupDir), "부속 폴더의 낡은 파일은 남지 않는다")
    #expect(!f.exists("ThinkTodo.store.migrating", in: f.groupDir), "임시 파일은 남지 않는다")
    #expect(f.groupDefaults.string(forKey: AppEnvironment.serverURLKey) == "http://127.0.0.1:8080")
    #expect(f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
  }

  /// 찌꺼기 청소는 아는 이름만 지운다.
  @Test func clearingLeftoversDoesNotTouchOtherFilesInTheGroupFolder() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    try f.write([("ThinkTodo.store-wal", "stale"), ("unrelated.txt", "keep")], in: f.groupDir)

    #expect(try f.run() == .migrated)

    #expect(f.bytes(of: "unrelated.txt", in: f.groupDir) == "keep")
  }

  /// 찌꺼기를 지우지 못하면 아무것도 복사하지 않고 던진다. 옛 저장소는 온전하고 표식도 없다.
  /// 설정은 맨 앞에서 이미 복사됐고 되돌리지 않는다(멱등이라 다음 실행에 무해하다).
  @Test func failureToClearLeftoversStopsBeforeCopyingAnything() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    try f.write([("ThinkTodo.store-wal", "stale")], in: f.groupDir)
    f.writeLegacySettings()
    let fileManager = ScriptedFileManager()
    fileManager.failRemovalOf = ["ThinkTodo.store-wal"]

    #expect(throws: ScriptedFileManager.Injected.self) { try f.run(fileManager) }

    #expect(!f.exists("ThinkTodo.store", in: f.groupDir), "본 파일은 만들어지지 않았다")
    #expect(fileManager.copiedTo.isEmpty)
    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)")
    }
    f.expectGroupHasLegacySettings()
    #expect(!f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
  }

  /// 본 파일은 임시 이름으로 맨 나중에 복사하고 이름을 바꿔 붙인다. 그래야 "본 파일이 있다 = 복사가 끝났다"가 성립한다.
  @Test func theMainStoreIsCopiedLastUnderATemporaryName() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    let fileManager = ScriptedFileManager()

    #expect(try f.run(fileManager) == .migrated)

    #expect(
      fileManager.copiedTo == [
        "ThinkTodo.store-wal", "ThinkTodo.store-shm", ".ThinkTodo.store_SUPPORT", "ThinkTodo.store.migrating",
      ])
    #expect(f.groupEntries().contains("ThinkTodo.store"))
    #expect(!f.groupEntries().contains("ThinkTodo.store.migrating"))
  }

  /// 마지막 이름 바꾸기에서 실패해도 그룹에는 저장소 파일이 남지 않는다(임시 파일 포함). 옛 저장소는 온전하다.
  @Test func aFailedFinalRenameLeavesTheGroupEmptyAndTheOldStoreIntact() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.writeLegacySettings()
    let fileManager = ScriptedFileManager()
    fileManager.failMoveOf = ["ThinkTodo.store.migrating"]

    #expect(throws: ScriptedFileManager.Injected.self) { try f.run(fileManager) }

    #expect(f.groupEntries().isEmpty, "복사한 것과 임시 파일을 지운다")
    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)")
    }
    f.expectGroupHasLegacySettings()
    #expect(!f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
  }

  @Test func doesNothingWhenSourceAndDestinationAreTheSameFile() throws {
    let f = try Fixture()
    try f.writeLegacyStore()

    let outcome = try LegacyStoreMigration.run(
      from: f.legacyStore, to: f.legacyStore, legacyDefaults: f.legacyDefaults, groupDefaults: f.groupDefaults)

    #expect(outcome == .nothingToMigrate)
    for file in Fixture.storeFiles { #expect(f.exists(file.path, in: f.legacyDir)) }
  }

  /// 복사 중 어디서 실패해도 그룹에는 저장소 파일이 남지 않고, 옛 저장소와 설정은 온전하며, 표식도 없다.
  /// 맨 앞에서 복사한 설정은 그룹에 남는다(되돌리지 않는다). 다음 실행이 멱등으로 이어받아 끝낸다.
  @Test(arguments: ["ThinkTodo.store-shm", ".ThinkTodo.store_SUPPORT", "ThinkTodo.store"])
  func aFailedCopyLeavesTheGroupStoreEmptyAndTheOldStoreIntactAndTheNextRunFinishes(failing: String) throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.writeLegacySettings()
    let fileManager = ScriptedFileManager()
    fileManager.failCopyOf = [failing]

    #expect(throws: ScriptedFileManager.Injected.self) { try f.run(fileManager) }

    #expect(f.groupEntries().isEmpty, "복사한 것을 지운다")
    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)")
    }
    #expect(f.legacyDefaults.string(forKey: AppEnvironment.serverURLKey) == "http://127.0.0.1:8080")
    f.expectGroupHasLegacySettings()
    #expect(!f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))

    #expect(try f.run() == .migrated)
    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.groupDir) == file.bytes, "그룹에 \(file.path)")
    }
    f.expectGroupHasLegacySettings()
    #expect(f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
  }

  /// 되돌리기는 이번에 복사한 것만 지운다.
  @Test func rollbackDoesNotTouchOtherFilesInTheGroupFolder() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    try f.write([("unrelated.txt", "keep")], in: f.groupDir)
    let fileManager = ScriptedFileManager()
    fileManager.failCopyOf = ["ThinkTodo.store"]

    #expect(throws: ScriptedFileManager.Injected.self) { try f.run(fileManager) }

    #expect(f.groupEntries() == ["unrelated.txt"])
  }
}
