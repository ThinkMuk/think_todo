import Foundation
import Observation
import ThinkTodoCore

/// 화면들이 쓰는 뷰모델을 한 곳에서 만들고 서로 이어 준다.
///
/// 어느 화면이 쓰든 같은 저장소를 보여 줘야 한다: 오늘 탭에서 완료한 것이 달력의 진행과 고른 날에 곧바로 보이고,
/// 달력에서 고른 날에서 내일로 미룬 것이 오늘 탭에서 사라진다. 그래서 로컬 쓰기가 끝나면 전부 다시 읽는다(`reloadAll`).
@MainActor @Observable
final class AppScreens {
  /// 오늘 탭. 날짜는 항상 `todayDate`다.
  let today: DayViewModel
  /// 달력에서 고른 날. 처음엔 오늘이다.
  let picked: DayViewModel
  let month: MonthViewModel
  let manage: ManageViewModel
  let settings: SettingsViewModel

  /// 오늘 탭이 보이는 날. 자정을 넘기면 `refreshForToday()`가 옮긴다.
  private(set) var todayDate: CalendarDate
  /// 마지막 로컬 쓰기가 띄운 다시 읽기. 화면은 기다리지 않는다. 테스트가 끝나는 때를 알려고 쓴다.
  @ObservationIgnored private(set) var pendingReload: Task<Void, Never>?

  /// 오늘 날짜. 테스트가 날짜가 바뀐 것을 흉내 내려고 끼운다.
  private let now: @MainActor () -> CalendarDate

  init(
    environment: AppEnvironment, scheduler: SyncScheduler,
    now: @escaping @MainActor () -> CalendarDate = { .today() }
  ) {
    // 오늘을 한 번만 읽어 모든 화면이 같은 날로 시작하게 한다(자정 즈음에 `.today()`를 따로 부르면 어긋날 수 있다).
    let start = now()
    let service = environment.service
    self.now = now
    todayDate = start
    today = DayViewModel(service: service, date: start, includesPast: true)
    picked = DayViewModel(service: service, date: start)
    month = MonthViewModel(service: service, today: start)
    manage = ManageViewModel(service: service)
    settings = SettingsViewModel(environment: environment, scheduler: scheduler)

    // 모든 저장 속성이 채워진 뒤에야 `self`를 쓸 수 있어서 신호는 만든 다음에 단다.
    // 로컬 저장소를 바꾸는 쓰기가 성공한 뒤의 신호는 여기 한 곳에서 정한다: 동기화 예약과, 모든 화면 다시 읽기.
    // 쓰기를 하는 두 하루 화면과 관리 화면이 같은 것을 받는다. 달력은 읽기만 해서 받지 않는다.
    // 뷰모델들이 이 클로저를 들고 있으므로 `self`를 약하게 잡는다(순환 참조를 막는다).
    // 이 신호는 쓴 뷰모델이 자기를 다시 읽기 전에 동기로 불린다. 겹쳐 읽는 것은 각 뷰모델의 `loadGeneration`이 막는다.
    let onLocalChange: @MainActor () -> Void = { [weak self] in
      scheduler.localChangeHappened()
      guard let self else { return }
      pendingReload = Task { await self.reloadAll() }
    }
    today.onLocalChange = onLocalChange
    picked.onLocalChange = onLocalChange
    manage.onLocalChange = onLocalChange
  }

  /// 저장소를 쓰는 화면들을 다시 읽는다. 동기화가 끝났을 때, 앞으로 나왔을 때, 로컬 쓰기 뒤에 부른다.
  func reloadAll() async {
    await today.load()
    await picked.load()
    await month.load()
    await manage.load()
  }

  /// 날짜가 바뀌었으면 오늘 탭을 새 날로 옮기고, 그 뒤 모두 다시 읽는다. 고른 날(`picked`)과 달력이 보이는 달은 그대로 둔다.
  func refreshForToday() async {
    let current = now()
    if current != todayDate {
      todayDate = current
      await today.select(current)
    }
    await reloadAll()
  }

  /// 달력에서 날을 고른다. 고른 날만 옮기고, 달력이 보이는 달은 바꾸지 않는다.
  func pick(_ date: CalendarDate) async {
    await picked.select(date)
  }
}
