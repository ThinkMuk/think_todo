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
    // 맥 사이드바의 주 카테고리가 읽는 주. 고른 날(`picked`)을 따른다. iOS는 만들지 않아 읽기가 늘지 않는다.
    let week: WeekViewModel
    /// 읽을거리·채용 카드들이 쓰는 모델. 만들 때는 캐시만 읽고 네트워크는 부르지 않는다.
    let feeds: FeedCenter
    /// 지금 시각. 카드의 "N분 전"과 채용 마감 글자, 새로 고침이 쓴다. 테스트가 시각을 고정하려고 끼운다.
    let clock: @MainActor () -> Date
    /// 칸 선택(곁 칸의 읽을거리/채용)처럼 화면이 기억하는 값을 두는 설정 묶음. 가져오기 모델이 쓰는 것과 같다(테스트는 버리는 묶음이다).
    let defaults: UserDefaults
    /// 미루기 날짜 고르기가 쓸 달 모델을 따로 만들려고 들고 있는 저장소(`makePostponeMonth`).
    private let service: TodoService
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
    now: @escaping @MainActor () -> CalendarDate = { .today() },
    clock: @escaping @MainActor () -> Date = { Date() }
  ) {
    // 오늘을 한 번만 읽어 모든 화면이 같은 날로 시작하게 한다(자정 즈음에 `.today()`를 따로 부르면 어긋날 수 있다).
    let start = now()
    let service = environment.service
    self.now = now
    todayDate = start
    today = DayViewModel(service: service, date: start, includesPast: true)
    picked = DayViewModel(service: service, date: start)
    #if os(macOS)
      week = WeekViewModel(service: service, date: start)
      feeds = FeedCenter(dependencies: environment.feeds, today: start, now: clock())
      self.clock = clock
      defaults = environment.feeds.defaults
      self.service = service
    #endif
    month = MonthViewModel(service: service, today: start)
    manage = ManageViewModel(service: service)
    settings = SettingsViewModel(environment: environment, scheduler: scheduler)

    // 모든 저장 속성이 채워진 뒤에야 `self`를 쓸 수 있어서 신호는 만든 다음에 단다.
    // 로컬 저장소를 바꾸는 쓰기가 성공한 뒤의 신호는 여기 한 곳에서 정한다: 동기화 예약과, 모든 화면 다시 읽기.
    // 쓰기를 하는 하루 화면들과 관리 화면이 같은 것을 받는다. 달력과 주는 읽기만 해서 받지 않는다.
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
    #if os(macOS)
      // 사람인 키를 저장하거나 지우면 채용 칸이 곧바로 새로 받는다(키가 없으면 요청 없이 "키 없음" 상태가 된다).
      // 받는 중이던 옛 키의 요청은 `keyChanged`가 버린다.
      settings.saramin.now = clock
      settings.saramin.onKeyChange = { [weak self] in
        guard let self else { return }
        await self.feeds.jobs.keyChanged(now: self.clock())
      }
    #endif
  }

  /// 저장소를 쓰는 화면들을 다시 읽는다. 동기화가 끝났을 때, 앞으로 나왔을 때, 로컬 쓰기 뒤에 부른다.
  func reloadAll() async {
    await today.load()
    await picked.load()
    #if os(macOS)
      await week.load()
    #endif
    await month.load()
    await manage.load()
  }

  /// 날짜가 바뀌었으면 오늘 탭을 새 날로 옮기고, 그 뒤 모두 다시 읽는다. 고른 날(`picked`)과 달력이 보이는 달은 그대로 둔다
  /// (맥의 주도 고른 날을 따르므로 그대로다).
  func refreshForToday() async {
    let current = now()
    if current != todayDate {
      todayDate = current
      await today.select(current)
    }
    await reloadAll()
  }

  /// 날을 고른다. 고른 날만 옮기고, 달력이 보이는 달은 바꾸지 않는다. 맥은 주도 함께 옮겨 읽는다.
  func pick(_ date: CalendarDate) async {
    #if os(macOS)
      // 주는 동기로 옮겨 호출 순서대로 따라가게 한다.
      week.show(date)
    #endif
    await picked.select(date)
    #if os(macOS)
      // 읽는 사이에 다른 날이 골라졌으면 주는 그 호출이 맡는다(늦게 끝난 쪽이 옛 날짜로 되돌리지 않게).
      guard picked.date == date else { return }
      await week.load()
    #endif
  }

  /// 딥링크로 날을 연다: 고른 날을 `date`로 옮기고, 달력이 보이는 달도 그 날이 속한 달로 맞춘다(`pick`은 달을 옮기지 않는다).
  /// 달은 동기로 먼저 옮겨 두고 읽는다. 앞으로 나올 때의 `reloadAll()`과 겹쳐도 고른 날과 달은 이미 정해져 있어 되돌아가지 않는다.
  func open(_ date: CalendarDate) async {
    month.show(date)
    await pick(date)
    await month.load()
  }

  #if os(macOS)
    /// 미루기 날짜 고르기(`PostponeDatePicker`)가 쓸 달 모델. 사이드바의 달(`month`)과 따로 만들어, 여기서 달을 넘겨도 사이드바는 그대로다.
    /// `date`가 속한 달을 보여 준다. 읽기는 화면이 한다(`load`).
    func makePostponeMonth(showing date: CalendarDate) -> MonthViewModel {
      MonthViewModel(service: service, year: date.year, month: date.month)
    }

    /// 고른 할 일을 가진 모델. 상세가 그 모델로 저장한다. 밀린 일은 오늘 모델, 날짜 칸은 고른 날 모델이다.
    /// 고른 날이 아닌 날짜면 nil이다.
    func model(for selection: MacSelection) -> DayViewModel? {
      switch selection.origin {
      case .overdue: today
      case .day(let date): picked.date == date ? picked : nil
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
