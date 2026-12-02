#if os(macOS)
  import Foundation
  import Observation
  import ThinkTodoCore

  /// 설정 화면의 사람인 키: 입력, 저장, 지우기, 연결 확인.
  /// 키는 주입된 키 보관소로만 간다(UserDefaults·로그·오류 글·캐시 파일에 두지 않는다). 입력하는 동안만 `keyText`에 있고 저장하면 비운다.
  /// 저장된 키는 화면에 올리지 않고 있는지(`hasKey`)만 안다. 메시지에는 키 값을 넣지 않는다.
  @MainActor @Observable
  final class SaraminKeyModel {
    /// 입력 중인 키. 저장하면 비운다. 비어 있으면 저장은 아무것도 하지 않는다(지우기는 `clear()`).
    var keyText = ""
    /// 보관소에 키가 있다. 값은 알려 주지 않는다. `refresh()`와 저장·지우기가 읽어 온다.
    private(set) var hasKey = false
    private(set) var isSaving = false
    private(set) var isChecking = false
    /// 마지막 "연결 확인"이나 저장 실패의 결과 글. 키를 바꾸면 지운다.
    private(set) var message: String?

    /// 연결 확인 때 쓰는 시각. 테스트가 고정하려고 끼운다.
    @ObservationIgnored var now: @MainActor () -> Date = { Date() }
    /// 키가 바뀐 뒤(저장·지움) 불린다. 채용 칸이 새로 받게 `AppScreens`가 달아 준다.
    @ObservationIgnored var onKeyChange: @MainActor () async -> Void = {}
    /// 저장·지움이 끝날 때마다 오른다. 그 전에 시작한 확인의 결과는 옛 키의 것이라 버린다.
    @ObservationIgnored private var generation = 0

    private let keyStore: any APIKeyStore
    private let fetcher: any FeedFetching

    init(keyStore: any APIKeyStore, fetcher: any FeedFetching) {
      self.keyStore = keyStore
      self.fetcher = fetcher
    }

    /// 입력칸에 저장하지 않은 키가 있다.
    var keyTextIsEdited: Bool { AppEnvironment.normalizedKey(keyText) != nil }

    /// 보관소를 읽어 `hasKey`를 맞춘다.
    func refresh() async {
      hasKey = AppEnvironment.normalizedKey(await keyStore.load()) != nil
    }

    /// 입력한 키(앞뒤 공백을 뗀 것)를 저장하고 입력칸을 비운다. 저장한 뒤 되읽어 맞는지 보고, 안 맞으면 입력을 남기고 알린다.
    func save() async {
      guard !isSaving, let key = AppEnvironment.normalizedKey(keyText) else { return }
      isSaving = true
      let entered = keyText
      message = nil
      await keyStore.save(key)
      let stored = AppEnvironment.normalizedKey(await keyStore.load())
      hasKey = stored != nil
      isSaving = false
      guard stored == key else {
        message = Self.notStoredMessage
        return
      }
      generation += 1
      // 저장하는 사이 더 입력했다면 그것은 남긴다.
      if keyText == entered { keyText = "" }
      await onKeyChange()
    }

    /// 저장된 키를 지운다. 입력 중인 글도 비운다.
    func clear() async {
      guard !isSaving else { return }
      isSaving = true
      keyText = ""
      message = nil
      await keyStore.save(nil)
      let stored = AppEnvironment.normalizedKey(await keyStore.load())
      hasKey = stored != nil
      isSaving = false
      guard stored == nil else {
        message = Self.notClearedMessage
        return
      }
      generation += 1
      await onKeyChange()
    }

    /// 키가 맞는지 한 번 불러 본다. 입력 중인 키가 있으면 그것을(저장 전에 확인할 수 있게), 없으면 저장된 키를 쓴다.
    /// 확인하는 사이 키를 저장하거나 지웠다면 옛 키의 결과라 버린다.
    func check() async {
      guard !isChecking else { return }
      isChecking = true
      defer { isChecking = false }
      message = nil
      let started = generation
      let key: String
      if let typed = AppEnvironment.normalizedKey(keyText) {
        key = typed
      } else {
        key = AppEnvironment.normalizedKey(await keyStore.load()) ?? ""
      }
      let result = await SaraminCheck.run(key: key, fetcher: fetcher, now: now())
      guard !Task.isCancelled, started == generation else { return }
      message = Self.message(for: result)
    }

    /// 키 값은 넣지 않는다.
    nonisolated static func message(for result: SaraminCheckResult) -> String {
      switch result {
      case .connected: "연결됐어요"
      case .badKey: "키가 맞지 않아요"
      case .quotaExceeded: "오늘 요청 한도를 다 썼어요"
      case .failed: "확인하지 못했어요"
      }
    }

    static let notStoredMessage = "키를 저장하지 못했어요. 입력은 그대로 두었으니 다시 저장해 주세요."
    static let notClearedMessage = "키를 지우지 못했어요. 다시 시도해 주세요."
  }

  /// 키가 출력에 섞이지 않게 한다(`AppEnvironment`와 같은 이유). 입력 중인 키가 `dump`에 보이지 않게 자식을 비운다.
  extension SaraminKeyModel: CustomReflectable {
    nonisolated var customMirror: Mirror { Mirror(self, children: []) }
  }
#endif
