import Foundation
import ThinkTodoCore
import os

/// 위젯이 타임라인을 만들 때 서버와 한 번 맞추는 일. WidgetKit을 모르는 순수 로직이라 테스트가 가짜 전송과 저장소로 돌린다.
/// 위젯에서 이 일을 거는 곳은 `WidgetSync`(`ThinkTodoWidget/WidgetSync.swift`)다.
///
/// 순서: 서버 주소와 키가 있는지 → 가드(`SyncGate.claim`: 방금 조작, 15분. 통과하면 같은 자리에서 시도 시각을 남긴다) → 동기화(마감 안에서).
/// 어느 쪽이든 던지지 않는다.
/// 로그에는 결과 이름만 남긴다(키, 주소, 본문은 남기지 않는다).
enum WidgetSyncRunner {
  /// 한 번의 동기화에 주는 시간. 타임라인 공급자가 오래 걸리면 WidgetKit이 그 갱신을 버리므로 짧게 자른다.
  /// 마감이 묶는 것은 네트워크 요청이다. 받은 변경을 저장소에 쓰는 시간은 묶지 않는다.
  static let timeout: TimeInterval = 10

  private static let logger = Logger(subsystem: "ThinkTodoWidget", category: "WidgetSync")

  /// 같은 프로세스 안의 여러 타임라인이 나눠 쓰는 진행 중 표시(`runShared`).
  static let inFlight = SyncInFlight()

  /// 같은 프로세스 안에서 동기화 하나를 나눈다. 위젯 여러 개(홈, 잠금화면)의 타임라인이 거의 동시에 불려도 서버는 한 번만 부른다.
  ///
  /// - 진행 중인 동기화가 있으면 뒤에 온 타임라인도 그 끝을 기다린 뒤 돌아온다(곧이어 읽을 때 방금 맞춘 변경이 보이게).
  ///   진행 중인 것이 없으면 자기가 한다(가드에 막히면 곧바로 `nil`이라 바로 읽는다).
  /// - 체크·날짜 고르기 직후의 타임라인은 시작하지도 합류하지도 않는다. 합류하면 최대 10초 동안 눌린 결과가 안 보인다.
  ///   `skippedRecentInteraction`으로 곧바로 돌아오고, 호출하는 쪽이 짧게 다시 만들게 한다(`SyncGate.refreshInterval`).
  /// - 백그라운드로 떼어 놓고 타임라인을 먼저 돌려주지 않는다. 프로세스가 멈출 때 저장소를 쓰던 중이면 SQLite 잠금이 남는다.
  @discardableResult
  static func runShared(
    store: any LocalStore, now: Date, defaults: UserDefaults, keyStore: any APIKeyStore,
    transport: any HTTPTransport, timeout: TimeInterval = WidgetSyncRunner.timeout,
    inFlight: SyncInFlight = WidgetSyncRunner.inFlight
  ) async -> SyncGate.Result? {
    if SyncGate.isRecentInteraction(now: now, last: SyncGate.lastInteraction(in: defaults)) {
      return await run(
        store: store, now: now, defaults: defaults, keyStore: keyStore, transport: transport, timeout: timeout)
    }
    switch await inFlight.enter() {
    case .joined(let result):
      return result
    case .starter:
      let result = await run(
        store: store, now: now, defaults: defaults, keyStore: keyStore, transport: transport, timeout: timeout)
      await inFlight.finish(result)
      return result
    }
  }

  /// 동기화해도 되면 하고 그 결과를 돌려준다. 가드에 막혀 건너뛰었으면 nil(기록도 하지 않는다).
  /// 주소나 키가 없으면 그 결과(`noServer`, `noKey`)만 남기고 돌려준다. 시도 시각은 남기지 않는다(네트워크를 부르지 않았다).
  /// 방금 조작이 있었으면 `skippedRecentInteraction`을 돌려주고 아무것도 남기지 않는다(시도 시각도, 마지막 결과도).
  /// 마감이 지나 끝났다면 `timeout`이다. 로컬 데이터는 어느 결과에서도 그대로 읽힌다.
  @discardableResult
  static func run(
    store: any LocalStore, now: Date, defaults: UserDefaults, keyStore: any APIKeyStore,
    transport: any HTTPTransport, timeout: TimeInterval = WidgetSyncRunner.timeout
  ) async -> SyncGate.Result? {
    guard let serverURL = SyncGate.serverURL(in: defaults) else {
      return finish(.noServer, in: defaults)
    }
    guard let apiKey = await keyStore.load()?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty else {
      return finish(.noKey, in: defaults)
    }
    // 시도 시각은 네트워크를 부르기 전에 남긴다(확인과 기록이 한 번에 끝난다). 뒤에 오는 다른 위젯과 인텐트가 같은 시각을 보고 건너뛴다.
    switch SyncGate.claim(now: now, in: defaults) {
    case .tooSoon:
      return nil
    case .recentInteraction:
      logger.info("위젯 동기화: 방금 조작이라 건너뜀")
      return .skippedRecentInteraction
    case .proceed:
      break
    }

    let deadline = DeadlineTransport(wrapping: transport, timeout: timeout)
    let engine = SyncEngine(
      store: store, api: HTTPSyncAPI(baseURL: serverURL, apiKey: apiKey, transport: deadline))
    let outcome = await engine.syncNow()
    // 마감이 지나 끊긴 요청은 엔진에게 오프라인 실패로 보인다. 마감에 걸렸는지는 전송 쪽이 안다.
    let result: SyncGate.Result = deadline.didExpire && outcome == .offline ? .timeout : SyncGate.result(for: outcome)
    return finish(result, in: defaults)
  }

  private static func finish(_ result: SyncGate.Result, in defaults: UserDefaults) -> SyncGate.Result {
    SyncGate.record(result, in: defaults)
    logger.info("위젯 동기화: \(result.rawValue, privacy: .public)")
    return result
  }
}

/// 전송 하나하나에 같은 마감 시각을 거는 감싸개. 마감이 지나면 요청을 보내지 않고, 보내는 중이면 끊고 `URLError(.timedOut)`을 던진다.
///
/// 바깥에서 동기화 전체를 시간제한으로 경합시키지 않는 이유: `SyncEngine.syncNow()`는 안에서 취소가 이어지지 않는 별도 작업을 만들어서,
/// 바깥을 취소해도 엔진은 계속 돌며 저장소를 쓴다. 여기서 던지면 엔진이 스스로 `.offline`으로 끝난다(미전송 표시는 그대로 남는다).
/// 요청 하나의 `URLSession` 시간제한만으로는 push 배치와 pull 쪽 수만큼 합이 늘어난다.
final class DeadlineTransport: HTTPTransport, Sendable {
  private enum Race: Sendable {
    case response(Data, HTTPURLResponse)
    case deadline
  }

  private let wrapped: any HTTPTransport
  private let deadline: ContinuousClock.Instant
  private let expired = OSAllocatedUnfairLock(initialState: false)

  init(wrapping wrapped: any HTTPTransport, timeout: TimeInterval) {
    self.wrapped = wrapped
    self.deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
  }

  /// 마감 때문에 요청이 막히거나 끊긴 적이 있다.
  var didExpire: Bool { expired.withLock { $0 } }

  func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    if ContinuousClock.now >= deadline { throw expire() }
    let wrapped = wrapped
    let deadline = deadline
    let first = try await withThrowingTaskGroup(of: Race.self) { group in
      group.addTask {
        let (data, response) = try await wrapped.send(request)
        return .response(data, response)
      }
      group.addTask {
        try await Task.sleep(until: deadline, clock: ContinuousClock())
        return .deadline
      }
      // 먼저 끝난 쪽이 이긴다. 진 쪽은 취소한다(진행 중인 요청도 구조적 취소로 끊긴다).
      defer { group.cancelAll() }
      return try await group.next()
    }
    switch first {
    case .response(let data, let response): return (data, response)
    case .deadline, nil: throw expire()
    }
  }

  private func expire() -> URLError {
    expired.withLock { $0 = true }
    return URLError(.timedOut)
  }
}

/// 같은 프로세스 안에서 진행 중인 동기화가 있는지를 쥐는 자리(`WidgetSyncRunner.runShared`).
///
/// 먼저 온 쪽이 `enter()`로 시작자가 되어 일하고 `finish(_:)`로 알린다. 그 사이에 `enter()`를 부른 쪽은 끝날 때까지 기다렸다가
/// 시작자의 결과를 받는다. 확인과 표시가 한 번의 `await` 없는 실행 안에서 끝나므로 시작자는 하나뿐이다.
/// 일 자체는 호출한 쪽에서 돈다(여기서 작업을 만들어 떼어 놓지 않는다).
actor SyncInFlight {
  enum Role: Equatable, Sendable {
    /// 진행 중인 것이 없었다. 호출한 쪽이 일하고 `finish(_:)`를 불러야 한다.
    case starter
    /// 진행 중인 동기화가 끝나기를 기다렸다. 값은 그 동기화의 결과다.
    case joined(SyncGate.Result?)
  }

  private var running = false
  private var waiters: [CheckedContinuation<SyncGate.Result?, Never>] = []

  /// 끝나기를 기다리는 쪽의 수. 테스트가 합류가 끝났는지 볼 때 쓴다.
  var waitingCount: Int { waiters.count }

  func enter() async -> Role {
    guard running else {
      running = true
      return .starter
    }
    return .joined(await withCheckedContinuation { waiters.append($0) })
  }

  /// 시작자가 일을 마쳤다. 기다리던 쪽을 모두 깨워 같은 결과를 준다.
  func finish(_ result: SyncGate.Result?) {
    running = false
    let waiting = waiters
    waiters = []
    for waiter in waiting { waiter.resume(returning: result) }
  }
}
