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
  @Test func movesTheStoreAndEveryCompanionAndLeavesNothingBehind() throws {
    let f = try Fixture()
    try f.writeLegacyStore()

    #expect(try f.run() == .migrated)

    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.groupDir) == file.bytes, "그룹에 \(file.path)")
      #expect(!f.exists(file.path, in: f.legacyDir), "옛 위치의 \(file.path)는 지운다")
    }
  }

  @Test func movesAStoreThatHasNoCompanions() throws {
    let f = try Fixture()
    try f.write([Fixture.storeFiles[0]], in: f.legacyDir)

    #expect(try f.run() == .migrated)

    #expect(f.groupEntries() == ["ThinkTodo.store"])
    #expect(!f.exists("ThinkTodo.store", in: f.legacyDir))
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

  @Test func runningTwiceMigratesOnce() throws {
    let f = try Fixture()
    try f.writeLegacyStore()

    #expect(try f.run() == .migrated)
    // 두 번째에는 옛 파일이 이미 없고 표식이 있다. 같은 이름의 새 옛 파일이 생겨도 건드리지 않는다.
    try f.writeLegacyStore()
    #expect(try f.run() == .alreadyMigrated)
    #expect(f.exists("ThinkTodo.store", in: f.legacyDir))
  }

  @Test func doesNothingWithoutAnOldStore() throws {
    let f = try Fixture()
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)

    #expect(try f.run() == .nothingToMigrate)

    #expect(f.groupEntries().isEmpty)
    #expect(f.groupDefaults.object(forKey: AppEnvironment.serverURLKey) == nil)
    #expect(!f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
  }

  /// 그룹에 본 파일이 있으면 복사가 끝난 저장소다(본 파일은 맨 나중에 이름이 붙는다). 덮지 않고, 곁파일도 옛 것도 그대로 둔다.
  @Test func neverOverwritesAStoreWhoseMainFileIsInTheGroup() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    try f.write([("ThinkTodo.store", "group-owned"), ("ThinkTodo.store-wal", "group-wal")], in: f.groupDir)
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)

    #expect(try f.run() == .groupStoreExists)

    #expect(f.bytes(of: "ThinkTodo.store", in: f.groupDir) == "group-owned")
    #expect(f.bytes(of: "ThinkTodo.store-wal", in: f.groupDir) == "group-wal")
    for file in Fixture.storeFiles { #expect(f.exists(file.path, in: f.legacyDir)) }
    #expect(f.groupDefaults.object(forKey: AppEnvironment.serverURLKey) == nil)
    #expect(!f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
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
      #expect(!f.exists(file.path, in: f.legacyDir), "옛 위치의 \(file.path)는 지운다")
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
  @Test func failureToClearLeftoversStopsBeforeCopyingAnything() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    try f.write([("ThinkTodo.store-wal", "stale")], in: f.groupDir)
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)
    let fileManager = ScriptedFileManager()
    fileManager.failRemovalOf = ["ThinkTodo.store-wal"]

    #expect(throws: ScriptedFileManager.Injected.self) { try f.run(fileManager) }

    #expect(!f.exists("ThinkTodo.store", in: f.groupDir), "본 파일은 만들어지지 않았다")
    #expect(fileManager.copiedTo.isEmpty)
    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)")
    }
    #expect(f.groupDefaults.object(forKey: AppEnvironment.serverURLKey) == nil)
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

  /// 마지막 이름 바꾸기에서 실패해도 그룹에는 아무것도 남지 않는다(임시 파일 포함). 옛 저장소는 온전하다.
  @Test func aFailedFinalRenameLeavesTheGroupEmptyAndTheOldStoreIntact() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)
    let fileManager = ScriptedFileManager()
    fileManager.failMoveOf = ["ThinkTodo.store.migrating"]

    #expect(throws: ScriptedFileManager.Injected.self) { try f.run(fileManager) }

    #expect(f.groupEntries().isEmpty, "복사한 것과 임시 파일을 지운다")
    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)")
    }
    #expect(f.groupDefaults.object(forKey: AppEnvironment.serverURLKey) == nil)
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

  /// 복사 중 어디서 실패해도 그룹에는 아무것도 남지 않고, 옛 저장소와 설정은 온전하며, 표식도 없다.
  @Test(arguments: ["ThinkTodo.store-shm", ".ThinkTodo.store_SUPPORT", "ThinkTodo.store"])
  func aFailedCopyLeavesTheGroupEmptyAndTheOldStoreIntact(failing: String) throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)
    let fileManager = ScriptedFileManager()
    fileManager.failCopyOf = [failing]

    #expect(throws: ScriptedFileManager.Injected.self) { try f.run(fileManager) }

    #expect(f.groupEntries().isEmpty, "복사한 것을 지운다")
    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.legacyDir) == file.bytes, "옛 위치의 \(file.path)")
    }
    #expect(f.legacyDefaults.string(forKey: AppEnvironment.serverURLKey) == "http://127.0.0.1:8080")
    #expect(f.groupDefaults.object(forKey: AppEnvironment.serverURLKey) == nil)
    #expect(!f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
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

  /// 복사가 모두 끝난 뒤의 지우기 실패는 이전을 되돌리지 않는다(되돌리면 반쯤 지워진 옛 저장소만 남는다).
  @Test func failureToRemoveTheOldFilesKeepsTheMigration() throws {
    let f = try Fixture()
    try f.writeLegacyStore()
    f.legacyDefaults.set("http://127.0.0.1:8080", forKey: AppEnvironment.serverURLKey)
    let fileManager = ScriptedFileManager()
    fileManager.failRemovalOf = ["ThinkTodo.store-wal"]

    #expect(try f.run(fileManager) == .migrated)

    for file in Fixture.storeFiles {
      #expect(f.bytes(of: file.path, in: f.groupDir) == file.bytes, "그룹에 \(file.path)")
    }
    #expect(f.groupDefaults.string(forKey: AppEnvironment.serverURLKey) == "http://127.0.0.1:8080")
    #expect(f.groupDefaults.bool(forKey: LegacyStoreMigration.markerKey))
    // 남은 옛 파일은 표식 때문에 다시 쓰이지 않는다.
    #expect(try f.run(fileManager) == .alreadyMigrated)
  }
}
