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
  #if os(macOS)
    // 맥 주간 보드의 전날·다음 날 칸과 주간 띠. 모두 고른 날(`picked`)에서 나온다. iOS는 만들지 않아 읽기가 늘지 않는다.
    let before: DayViewModel
    let after: DayViewModel
    let week: WeekViewModel
    /// 읽을거리·채용 카드들이 쓰는 모델. 만들 때는 캐시만 읽고 네트워크는 부르지 않는다.
    let feeds: FeedCenter
  #endif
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
    #if os(macOS)
      before = DayViewModel(service: service, date: start.adding(days: -1))
      after = DayViewModel(service: service, date: start.adding(days: 1))
      week = WeekViewModel(service: service, date: start)
      feeds = FeedCenter(dependencies: environment.feeds, today: start, now: Date())
    #endif
    month = MonthViewModel(service: service, today: start)
    manage = ManageViewModel(service: service)
    settings = SettingsViewModel(environment: environment, scheduler: scheduler)

    // 모든 저장 속성이 채워진 뒤에야 `self`를 쓸 수 있어서 신호는 만든 다음에 단다.
    // 로컬 저장소를 바꾸는 쓰기가 성공한 뒤의 신호는 여기 한 곳에서 정한다: 동기화 예약과, 모든 화면 다시 읽기.
    // 쓰기를 하는 하루 화면들(맥은 전날·다음 날 칸도)과 관리 화면이 같은 것을 받는다. 달력과 주간 띠는 읽기만 해서 받지 않는다.
    // 뷰모델들이 이 클로저를 들고 있으므로 `self`를 약하게 잡는다(순환 참조를 막는다).
    // 이 신호는 쓴 뷰모델이 자기를 다시 읽기 전에 동기로 불린다. 겹쳐 읽는 것은 각 뷰모델의 `loadGeneration`이 막는다.
    let onLocalChange: @MainActor () -> Void = { [weak self] in
      scheduler.localChangeHappened()
      guard let self else { return }
      pendingReload = Task { await self.reloadAll() }
    }
    today.onLocalChange = onLocalChange
    picked.onLocalChange = onLocalChange
    #if os(macOS)
      before.onLocalChange = onLocalChange
      after.onLocalChange = onLocalChange
    #endif
    manage.onLocalChange = onLocalChange
  }

  /// 저장소를 쓰는 화면들을 다시 읽는다. 동기화가 끝났을 때, 앞으로 나왔을 때, 로컬 쓰기 뒤에 부른다.
  func reloadAll() async {
    await today.load()
    await picked.load()
    #if os(macOS)
      await before.load()
      await after.load()
      await week.load()
    #endif
    await month.load()
    await manage.load()
  }

  /// 날짜가 바뀌었으면 오늘 탭을 새 날로 옮기고, 그 뒤 모두 다시 읽는다. 고른 날(`picked`)과 달력이 보이는 달은 그대로 둔다
  /// (맥의 전날·다음 날·주도 고른 날을 따르므로 그대로다).
  func refreshForToday() async {
    let current = now()
    if current != todayDate {
      todayDate = current
      await today.select(current)
    }
    await reloadAll()
  }

  /// 날을 고른다. 고른 날만 옮기고, 달력이 보이는 달은 바꾸지 않는다. 맥은 전날·다음 날·주를 함께 옮겨 읽는다.
  func pick(_ date: CalendarDate) async {
    #if os(macOS)
      // 주는 동기로 옮겨 호출 순서대로 따라가게 한다.
      week.show(date)
    #endif
    await picked.select(date)
    #if os(macOS)
      // 읽는 사이에 다른 날이 골라졌으면 나머지는 그 호출이 맡는다(늦게 끝난 쪽이 옛 날짜로 되돌리지 않게).
      guard picked.date == date else { return }
      await before.select(date.adding(days: -1))
      guard picked.date == date else { return }
      await after.select(date.adding(days: 1))
      guard picked.date == date else { return }
      await week.load()
    #endif
  }

  #if os(macOS)
    /// 고른 할 일을 가진 모델. 상세가 그 모델로 저장한다. 밀린 일은 오늘 모델, 날짜 칸은 그 날짜를 든 모델(고른 날, 전날, 다음 날 순)이다.
    /// 보이는 세 날짜 밖이면 nil이다.
    func model(for selection: MacSelection) -> DayViewModel? {
      switch selection.origin {
      case .overdue: today
      case .day(let date): [picked, before, after].first { $0.date == date }
      }
    }

    /// 선택이 가리키는 할 일. 밀린 일은 오늘 브리핑의 밀린 일 행에 있을 때만 찾는다.
    /// 방금 끝낸 행은 자리 정리 전까지 남아 선택이 이어지고, 정리되거나 오늘로 미뤄 행이 빠지면 nil이다(상세가 스스로 닫힌다).
    func todo(for selection: MacSelection) -> Todo? {
      if selection.origin == .overdue, !today.briefing.overdue.contains(where: { $0.id == selection.id }) {
        return nil
      }
      return model(for: selection)?.todo(id: selection.id)
    }
  #endif
}
