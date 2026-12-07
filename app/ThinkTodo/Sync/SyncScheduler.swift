import Foundation
import Observation
import ThinkTodoCore

/// 동기화 시도 한 번의 결과. 서버 주소나 키가 없어 시도하지 못한 것(`skipped`)은 서버가 키를 거절한 것
/// (`.finished(.unauthorized)`)과 다르다. 앞의 것은 로컬로만 쓰는 정상 상태라 거절로 보이지 않는다.
enum SyncAttempt {
  case skipped
  case finished(SyncEngine.Outcome)
}

/// 스케줄러가 서버에 대해 아는 것. 엔진은 서버 주소나 키가 바뀔 때마다 새로 만들어지므로 구현은 시도마다 현재 것을 읽는다.
@MainActor
protocol SyncConnection {
  /// 서버 주소나 키가 없으면 `.skipped`.
  func run() async -> SyncAttempt
}

/// `AppEnvironment`의 `sync`를 쓸 때마다 읽는 연결.
@MainActor
struct EnvironmentSyncConnection: SyncConnection {
  private let environment: AppEnvironment
  /// 서버를 부르기 직전에 알린다(주소나 키가 없어 건너뛰는 시도에는 부르지 않는다).
  /// 아이폰 위젯이 앱이 끝나기 전에 같은 서버를 또 부르지 않게 시도 시각을 남기는 자리(`SyncGate.recordStart`)가 건다. 기본은 아무것도 하지 않는다.
  private let onStart: @MainActor () -> Void

  init(_ environment: AppEnvironment, onStart: @escaping @MainActor () -> Void = {}) {
    self.environment = environment
    self.onStart = onStart
  }

  func run() async -> SyncAttempt {
    // 앱을 켠 직후 키체인 읽기가 끝나기 전의 시도가 `.skipped`로 지나가지 않게 기다린다.
    await environment.ready()
    guard let sync = environment.sync else { return .skipped }
    onStart()
    return .finished(await sync.syncNow())
  }
}

/// 언제 동기화할지를 정한다. 동기화 자체(push, pull, 병합)는 코어 `SyncEngine`이 한다.
///
/// - 앞으로 나오면 곧바로 한 번 하고, 앞에 있는 동안 60초마다 한다(`appBecameActive`, `appEnteredBackground`).
/// - 로컬 변경은 2초 동안 모았다가 한 번 한다(`localChangeHappened`). 첫 변경이 창을 열고, 창 안의 변경은 같은 동기화에 실린다.
/// - 실행 중에 요청이 오면 겹쳐 시작하지 않고, 끝난 뒤 한 번 더 한다. 실행 중이던 것이 요청 직전의 변경을 못 실었을 수 있다.
///
/// 결과 처리: `.unauthorized`는 서버가 키를 거절한 것이다. 같은 키로 다시 해도 같은 결과라 `keyRejected`를 켜고, 켜져 있는
/// 동안 자동 신호(앞으로 나옴, 로컬 변경, 60초 주기)는 요청을 보내지 않는다. 화면에 알릴 뿐 묻거나 막지 않는다.
/// 사용자가 누른 "지금 동기화"는 거절 상태에서도 한 번 보내고, 성공하면 거절이 풀린다. 키나 서버 주소가 바뀌어도
/// 풀린다(`connectionDidChange`). 오프라인은 조용히 넘기고 다음 기회에 다시 한다. `.pushRejected`는 조용하지만
/// 설정 화면에서 보이게 `hasRejectedChanges`에 남는다(서버와 맞을 때까지).
///
/// 세션 세대(`sessionGeneration`): 키나 서버 주소가 바뀔 때마다 올라간다. 실행은 시작할 때의 세대를 들고 있다가 끝났을 때
/// 달라져 있으면 그 결과를 무시한다(옛 키나 옛 서버의 결과가 새 연결의 상태를 바꾸지 않게: 거절, 맞춘 시각,
/// 마지막 결과, 형식 오류 알림 모두). 엔진이 돈 실행이 끝났다는 알림(`onDataChanged`, 끝난 실행 알림)은 세대와 상관없이 그대로다.
@MainActor @Observable
final class SyncScheduler {
  /// 시간에 대한 모든 것. 테스트가 시계를 바꿔 끼운다.
  struct Timing: Sendable {
    var debounce: Duration = .seconds(2)
    var period: Duration = .seconds(60)
    var sleep: @MainActor @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var now: @Sendable () -> Date = { Date() }
  }

  private let connection: any SyncConnection
  private let timing: Timing
  /// 로컬 데이터가 바뀌었을 수 있을 때 부른다: 로컬 변경마다, 엔진이 돈 동기화 실행이 끝날 때마다(건너뛴 실행은 제외).
  /// 아침 알림과 위젯 갱신처럼 데이터가 바뀌면 다시 계산할 것들이 건다. 연달아 불릴 수 있으니 받는 쪽이 합친다.
  private let onDataChanged: @MainActor () -> Void
  /// 서버와 맞췄을 때(`.synced`, `.pushRejected`) 그 결과와 시각을 알린다. `lastSyncedAt`을 쓰는 자리와 같다.
  /// 위젯이 앱이 방금 맞춘 직후에 또 서버를 부르지 않게 시각을 남기는 곳(iOS)이 건다. 기본은 아무것도 하지 않는다.
  private let onSynced: @MainActor (SyncEngine.Outcome, Date) -> Void

  /// 서버가 지금의 키를 거절했다(401). 켜져 있는 동안 자동 신호는 요청을 보내지 않는다.
  /// 사용자가 누른 동기화의 성공(`.synced`, `.pushRejected`), 연결 확인의 `.ok`, 키나 서버 주소 변경이 끈다.
  private(set) var keyRejected = false
  /// 마지막으로 서버와 맞춘 시각(`.synced`와 `.pushRejected`: pull까지 끝난 경우). 앱을 끄면 잊는다.
  private(set) var lastSyncedAt: Date?
  /// 마지막으로 시도한 결과. 건너뛴 시도는 남기지 않는다.
  private(set) var lastOutcome: SyncEngine.Outcome?
  /// 서버가 형식 오류로 거절한 변경이 있다. `.pushRejected`가 켜고, 서버와 다시 맞은 `.synced`가 끈다(오프라인이나 401로는 안 꺼진다).
  private(set) var hasRejectedChanges = false
  private(set) var isSyncing = false
  /// 끝난 실행 수(건너뛴 것 포함). 화면이 숫자를 다시 읽는 신호로 쓴다.
  private(set) var finishedRuns = 0

  /// 키나 서버 주소가 바뀔 때마다 올라가는 번호. 값 자체에는 뜻이 없고 같은지만 본다.
  @ObservationIgnored private(set) var sessionGeneration = 0

  @ObservationIgnored private var needsAnotherRun = false
  /// 쌓인 요청 가운데 사용자가 누른 것이 있다. 자동 요청만 쌓였다면 거절 상태에서는 다시 돌지 않는다.
  @ObservationIgnored private var needsManualRun = false
  /// 예약한 시작이 아직 돌지 않았다. 앞으로 나옴 신호가 겹쳐 올 때 한 번만 시작하려고 본다.
  @ObservationIgnored private var startPending = false
  @ObservationIgnored private var debounceTask: Task<Void, Never>?
  @ObservationIgnored private var periodicTask: Task<Void, Never>?
  @ObservationIgnored private var runListeners: [Int: AsyncStream<Void>.Continuation] = [:]
  @ObservationIgnored private var nextListenerID = 0

  init(
    connection: any SyncConnection, timing: Timing = Timing(),
    onDataChanged: @escaping @MainActor () -> Void = {},
    onSynced: @escaping @MainActor (SyncEngine.Outcome, Date) -> Void = { _, _ in }
  ) {
    self.connection = connection
    self.timing = timing
    self.onDataChanged = onDataChanged
    self.onSynced = onSynced
  }

  // MARK: - 신호

  /// 앞으로 나왔다. 곧바로 한 번 하고 앞에 있는 동안 주기적으로 한다(키가 거절된 동안은 요청을 보내지 않는다).
  /// 시작이 이미 예약됐거나 실행 중이면 또 시작하지 않는다(앱을 켠 직후 신호가 겹쳐 와도 한 번이다).
  func appBecameActive() {
    periodicTask?.cancel()
    // 자는 동안 `self`를 붙들지 않는다: 창이 닫혀 스케줄러가 사라지면 다음 깨어남에서 끝난다.
    periodicTask = Task { [weak self, timing] in
      while true {
        do { try await timing.sleep(timing.period) } catch { return }
        guard let self else { return }
        await self.runRequested(manual: false)
      }
    }
    guard !isSyncing, !startPending else { return }
    requestRun(manual: false)
  }

  /// 뒤로 갔다. 주기 동기화를 멈춘다(2초 창이 열려 있으면 그것은 그대로 끝낸다).
  func appEnteredBackground() {
    periodicTask?.cancel()
    periodicTask = nil
  }

  /// 로컬 저장소가 바뀌었다. 창이 열려 있지 않으면 2초짜리 창을 연다.
  func localChangeHappened() {
    onDataChanged()
    guard debounceTask == nil else { return }
    debounceTask = Task { [weak self, timing] in
      try? await timing.sleep(timing.debounce)
      guard let self else { return }
      self.debounceTask = nil
      await self.runRequested(manual: false)
    }
  }

  /// 지금 동기화한다(설정 화면의 버튼). 키가 거절된 상태에서도 한 번 보낸다. 이미 실행 중이면 끝난 뒤 한 번 더 한다.
  func syncNow() {
    requestRun(manual: true)
  }

  /// 키나 서버 주소가 바뀌었다. 옛 연결에서 도는 실행의 401은 새 연결과 상관없으므로 세대를 올리고, 거절을 풀고, 동기화해 본다.
  /// 환경이 연결을 바꾼 뒤에 부른다(`AppEnvironment`는 바꾸는 동안 `sync`를 비워 두므로 그 사이에는 새 실행이 시작되지 않는다).
  func connectionDidChange() {
    sessionGeneration += 1
    keyRejected = false
    syncNow()
  }

  /// "연결 확인"이 키를 확인했다(`.ok`). `generation`은 확인을 시작할 때의 `sessionGeneration`이다. 그 사이 연결이
  /// 바뀌었다면 옛 키의 확인이므로 아무것도 하지 않는다. 아니면 거절을 풀고 동기화한다.
  func connectionWasVerified(startedIn generation: Int) {
    guard generation == sessionGeneration else { return }
    keyRejected = false
    syncNow()
  }

  private func requestRun(manual: Bool) {
    startPending = true
    Task { [weak self] in
      self?.startPending = false
      await self?.runRequested(manual: manual)
    }
  }

  // MARK: - 실행

  /// `manual`은 사용자가 누른 것. 아니면 자동 신호이고, 키가 거절된 동안에는 요청을 보내지 않는다.
  private func runRequested(manual: Bool) async {
    if !manual && keyRejected { return }
    if isSyncing {
      needsAnotherRun = true
      needsManualRun = needsManualRun || manual
      return
    }
    isSyncing = true
    repeat {
      needsAnotherRun = false
      needsManualRun = false
      let generation = sessionGeneration
      let attempt = await connection.run()
      handle(attempt, startedIn: generation)
      if case .finished = attempt { onDataChanged() }
      finishedRuns += 1
      // 엔진은 쪽마다 저장소에 병합하므로 중간에 끊겨 offline이나 unauthorized로 끝나도 저장소는 바뀌어 있을 수 있다.
      // 엔진이 돌지 않은 skipped만 알리지 않는다.
      if case .finished = attempt {
        for listener in runListeners.values { listener.yield() }
      }
      // 실행 중에 쌓인 자동 요청은 거절된 키로 한 번 더 보내지 않는다. 사용자가 누른 것만 이어서 보낸다.
    } while needsAnotherRun && (needsManualRun || !keyRejected)
    needsAnotherRun = false
    needsManualRun = false
    isSyncing = false
  }

  private func handle(_ attempt: SyncAttempt, startedIn generation: Int) {
    guard case .finished(let outcome) = attempt else { return }
    // 도는 사이 키나 서버 주소가 바뀌었다면 이 결과는 지난 연결의 것이다. 새 연결의 상태에는 아무것도 쓰지 않는다.
    guard generation == sessionGeneration else { return }
    switch outcome {
    case .synced:
      lastOutcome = outcome
      let syncedAt = timing.now()
      lastSyncedAt = syncedAt
      onSynced(outcome, syncedAt)
      hasRejectedChanges = false
      keyRejected = false
    case .pushRejected:
      // push가 400이면 서버가 키는 받아들인 것이다(형식 오류는 다른 문제라 `hasRejectedChanges`가 따로 알린다).
      lastOutcome = outcome
      let syncedAt = timing.now()
      lastSyncedAt = syncedAt
      onSynced(outcome, syncedAt)
      hasRejectedChanges = true
      keyRejected = false
    case .offline:
      // 서버에 닿지 못했다. 키가 맞는지는 모르므로 거절 상태를 바꾸지 않는다.
      lastOutcome = outcome
    case .unauthorized:
      lastOutcome = outcome
      keyRejected = true
    }
  }

  // MARK: - 끝난 실행 알림

  /// 엔진이 돈 실행(skipped가 아닌 모든 결과)이 끝날 때마다 `body`를 부른다. 부르는 작업이 취소되면 끝난다.
  /// `body`가 도는 사이 끝난 실행은 하나로 합쳐 한 번만 알린다(`body`가 끝나면 그 뒤의 저장소를 읽으므로 빠지는 것은 없다).
  func forEachFinishedRun(_ body: @MainActor () async -> Void) async {
    let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
    let id = nextListenerID
    nextListenerID += 1
    runListeners[id] = continuation
    defer { runListeners.removeValue(forKey: id) }
    for await _ in stream { await body() }
  }
}
