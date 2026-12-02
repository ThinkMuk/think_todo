import Foundation
import os

/// 맥이 팀 서명으로 앱 그룹 컨테이너를 처음 쓰게 될 때, 옛 위치(`Application Support/ThinkTodo`)의 저장소와 설정을 그룹으로 옮긴다.
/// 저장소를 열기 전에 앱이 한 번만 돌린다(`AppEnvironment.init`). 위젯은 돌리지 않는다.
/// 설정 키 상수가 메인 액터 타입에 있어 이 타입도 메인 액터다(호출하는 `AppEnvironment.init`이 메인 액터다).
///
/// 순서: 곁파일(`-wal`, `-shm`, 부속 폴더) 복사 → 본 파일을 임시 이름으로 복사 → 이름 바꾸기 → 설정 키 복사 → 표식 → 옛 파일 지우기.
/// - 그룹에 본 파일이 있다 = 복사가 끝났다(본 파일은 맨 마지막 이름 바꾸기로 생긴다). 그때는 아무것도 덮지 않는다(`.groupStoreExists`).
/// - 본 파일 없이 곁파일이나 임시 파일만 있으면 끊긴 복사의 찌꺼기다. 아는 이름만 지우고 다시 옮긴다.
/// - 복사나 이름 바꾸기 중 실패하면 이번에 복사한 것(임시 파일 포함)을 지우고 던진다(옛 저장소는 그대로, 표식 없음). 앱은 시작 오류 화면을 보이고 다음에 다시 시도한다.
/// - 지우기 실패는 이전을 되돌리지 않는다: 그룹에는 이미 한 벌이 있고 표식이 있어 옛 파일은 다시 쓰이지 않는다. 되돌리면 반쯤 지워진 옛 저장소만 남는다.
/// - 옛 설정 키는 지우지 않는다. 설정 묶음(suite)은 앱 도메인으로 넘어 읽지 않으므로(확인함) 남아 있어도 그룹 값을 가리지 않는다.
@MainActor
enum LegacyStoreMigration {
  enum Outcome: Equatable {
    /// 옮길 것이 없다(옛 저장소 파일이 없거나, 옛 위치와 그룹이 같은 파일이다).
    case nothingToMigrate
    /// 표식이 있다: 이미 옮겼다.
    case alreadyMigrated
    /// 그룹에 본 저장소 파일이 이미 있어 덮지 않았다.
    case groupStoreExists
    /// 옮겼다.
    case migrated
  }

  /// 그룹 설정 묶음에 남기는 이전 표식.
  static let markerKey = "legacyStoreMigrated"

  /// 본 저장소를 복사할 때 쓰는 임시 이름의 꼬리(`ThinkTodo.store.migrating`). 같은 폴더에서 rename하려고 그룹 폴더에 둔다.
  nonisolated static let temporarySuffix = ".migrating"

  /// 옮길 설정 키(앱이 `UserDefaults`에 두는 것 전부). 새 키를 앱에 더하면 여기에도 더한다.
  static var defaultsKeys: [String] {
    [
      AppEnvironment.serverURLKey,
      MorningNotificationModel.enabledKey,
      MorningNotificationModel.hourKey,
      MorningNotificationModel.minuteKey,
      MaeilMailModel.trackDefaultsKey,
      AsideSide.storageKey,
    ]
  }

  private static let logger = Logger(subsystem: "com.thinkmuk.thinktodo", category: "LegacyStoreMigration")

  /// `legacyStoreURL`의 저장소를 `groupStoreURL`로 옮긴다. 던지면 그룹에는 아무것도 남지 않는다.
  @discardableResult
  static func run(
    from legacyStoreURL: URL, to groupStoreURL: URL,
    legacyDefaults: UserDefaults, groupDefaults: UserDefaults,
    fileManager: FileManager = .default
  ) throws -> Outcome {
    let source = legacyStoreURL.standardizedFileURL
    let destination = groupStoreURL.standardizedFileURL
    guard source != destination else { return .nothingToMigrate }
    if groupDefaults.bool(forKey: markerKey) { return .alreadyMigrated }
    guard fileManager.fileExists(atPath: source.path) else { return .nothingToMigrate }

    // 그룹에 본 파일이 있으면 복사가 끝난 저장소다(본 파일은 맨 나중에 이름이 붙는다).
    if fileManager.fileExists(atPath: destination.path) { return .groupStoreExists }

    // 본 파일 없이 곁파일이나 임시 파일만 있으면 끊긴 복사의 찌꺼기다. 지우고 다시 옮긴다.
    // 아는 이름만 지운다(그룹 폴더의 다른 파일은 건드리지 않는다). 지우지 못하면 복사하지 않고 던진다.
    let temporary = temporaryURL(of: destination)
    for leftover in companionFiles(of: destination) + [temporary] where fileManager.fileExists(atPath: leftover.path) {
      try fileManager.removeItem(at: leftover)
    }

    try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    // 곁파일을 먼저, 본 파일은 임시 이름으로 맨 나중에 복사한다. 이름 바꾸기가 끝나야 그룹에 본 파일이 생긴다.
    let copies = zip(companionFiles(of: source), companionFiles(of: destination)).map { ($0, $1) } + [(source, temporary)]
    var touched: [URL] = []
    do {
      for (from, to) in copies where fileManager.fileExists(atPath: from.path) {
        touched.append(to)
        try fileManager.copyItem(at: from, to: to)
      }
      try fileManager.moveItem(at: temporary, to: destination)
    } catch {
      for url in touched.reversed() { try? fileManager.removeItem(at: url) }
      throw error
    }

    for key in defaultsKeys {
      if let value = legacyDefaults.object(forKey: key) { groupDefaults.set(value, forKey: key) }
    }
    groupDefaults.set(true, forKey: markerKey)

    for from in storeFiles(of: source) where fileManager.fileExists(atPath: from.path) {
      do {
        try fileManager.removeItem(at: from)
      } catch {
        logger.error(
          "옛 저장소 파일을 지우지 못했다: \(from.lastPathComponent, privacy: .public) (\(error.localizedDescription, privacy: .public))"
        )
      }
    }
    return .migrated
  }

  /// 저장소가 본 파일 곁에 남기는 것을 복사할 순서대로: 로그, 공유 메모리, 부속 폴더.
  private static func companionFiles(of store: URL) -> [URL] {
    let directory = store.deletingLastPathComponent()
    let name = store.lastPathComponent
    return [
      directory.appending(path: "\(name)-wal"),
      directory.appending(path: "\(name)-shm"),
      directory.appending(path: ".\(name)_SUPPORT", directoryHint: .isDirectory),
    ]
  }

  /// 저장소가 디스크에 남기는 것 전부: 곁파일들과 본 파일(마지막).
  private static func storeFiles(of store: URL) -> [URL] {
    companionFiles(of: store) + [store]
  }

  /// 본 파일을 복사해 두는 임시 이름. 같은 폴더에 두어야 이름 바꾸기가 한 번에 끝난다.
  private static func temporaryURL(of store: URL) -> URL {
    store.deletingLastPathComponent().appending(path: store.lastPathComponent + temporarySuffix)
  }
}
