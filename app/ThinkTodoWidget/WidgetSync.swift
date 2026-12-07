#if os(iOS)
  import Foundation
  import ThinkTodoCore
  import ThinkTodoPersistence

  /// 아이폰 위젯이 타임라인을 만들 때 서버와 한 번 맞춘다(체크·날짜 고르기·주기 갱신 모두 같은 길로 온다).
  /// 맥 위젯은 동기화하지 않는다(맥 앱이 앞에 있을 때 맞춘다). 규칙과 시간제한은 `SyncGate`, `WidgetSyncRunner`에 있다.
  ///
  /// 서버 주소는 앱이 앱 그룹 설정에 적어 둔 값이고, 키는 앱이 앱 그룹 키체인에 둔 값을 읽기만 한다(위젯은 키를 쓰거나 옮기지 않는다).
  enum WidgetSync {
    /// 가드를 넘으면 서버와 맞추고(요청은 10초 안에 끝낸다. 받은 변경을 저장소에 쓰는 시간은 묶지 않는다), 아니면 아무것도 하지 않는다.
    /// 던지지 않는다. 호출하는 쪽은 이어서 로컬을 읽는다. 읽기와 같은 저장소 인스턴스를 받아 맞춘 결과를 곧바로 읽게 한다.
    ///
    /// 같은 프로세스에서 다른 타임라인이 맞추는 중이면 그 끝까지 기다린다(`WidgetSyncRunner.runShared`).
    /// 돌려주는 값으로 다음 타임라인을 언제 다시 만들지 정한다(`SyncGate.refreshInterval(after:)`): 방금 조작이라 건너뛰었으면 짧게 다시 만든다.
    @discardableResult
    static func syncIfDue(store: SwiftDataStore, now: Date) async -> SyncGate.Result? {
      await WidgetSyncRunner.runShared(
        store: store, now: now, defaults: SharedStoreLocation.userDefaults,
        keyStore: KeychainAPIKeyStore.syncKey(readOnly: true), transport: URLSessionTransport(session: session))
    }

    /// 시간제한은 `WidgetSyncRunner`의 마감이 정한다. 세션 값은 그 밑의 안전망이다(요청 하나가 마감보다 오래 매달리지 않게).
    /// 임시 구성이라 쿠키와 캐시를 디스크에 남기지 않는다.
    private static let session: URLSession = {
      let configuration = URLSessionConfiguration.ephemeral
      configuration.timeoutIntervalForRequest = WidgetSyncRunner.timeout
      configuration.timeoutIntervalForResource = WidgetSyncRunner.timeout
      configuration.waitsForConnectivity = false
      return URLSession(configuration: configuration)
    }()
  }
#endif
