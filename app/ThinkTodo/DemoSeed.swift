#if DEBUG
  import Foundation
  import SwiftUI
  import ThinkTodoCore

  /// 스크린샷용 데모 데이터. 실행 인자 `-seedDemo`가 있고 저장소에 카테고리·할 일·루틴이 하나도 없을 때만 넣는다.
  /// 서버 주소가 설정돼 있으면 넣지 않는다(데모 레코드가 동기화로 실제 서버에 올라가는 것을 막는다).
  /// DEBUG 빌드에만 있다(이 파일 전체가 `#if DEBUG` 안이라 Release에는 심벌이 들어가지 않는다).
  /// 코어의 `TodoService`로 넣으므로 레코드는 화면에서 만든 것과 같다.
  enum DemoSeed {
    static let argument = "-seedDemo"

    static func isRequested(in arguments: [String]) -> Bool {
      arguments.contains(argument)
    }

    /// 서버 주소가 저장돼 있으면 true. `AppEnvironment`가 시작할 때 서버 주소로 받아들이는 값과 같은 기준이다
    /// (키가 없거나, URL로 읽히지 않거나, http·https와 호스트가 없는 값이면 서버가 없는 것).
    @MainActor
    static func isServerConfigured(defaults: UserDefaults) -> Bool {
      guard let saved = defaults.string(forKey: AppEnvironment.serverURLKey), let url = URL(string: saved) else {
        return false
      }
      return AppEnvironment.origin(of: url) != nil
    }

    /// 요청이 있고 서버 주소가 없고 카테고리·할 일·루틴이 하나도 없을 때만 true. 삭제 표시가 된 레코드도 있는 것으로 센다.
    /// `hasServer`는 `isServerConfigured`의 결과다. 기본값이 false라 호출하는 쪽이 넘기지 않으면 서버 없음으로 본다.
    static func shouldSeed(arguments: [String], existing: ChangeSet, hasServer: Bool = false) -> Bool {
      isRequested(in: arguments) && !hasServer
        && existing.categories.isEmpty && existing.todos.isEmpty && existing.routines.isEmpty
    }

    /// 요청·서버 없음·빈 저장소 조건이 맞으면 `seed`로 넣고 true. 아니면 아무것도 쓰지 않고 false.
    @discardableResult
    static func seedIfRequested(
      arguments: [String], store: any LocalStore, service: TodoService, today: CalendarDate = .today(),
      hasServer: Bool = false
    ) async throws -> Bool {
      guard isRequested(in: arguments), !hasServer else { return false }
      guard shouldSeed(arguments: arguments, existing: try await store.fetchAll(), hasServer: hasServer) else {
        return false
      }
      try await seed(service: service, today: today)
      return true
    }

    // MARK: - 넣을 데이터

    /// 한 할 일. `category`는 `categories`의 자리 번호이고 nil이면 미분류다.
    private struct Item {
      let title: String
      let category: Int?
      var isDone = false
      var memo: String?
    }

    private static let study = 0
    private static let workout = 1
    private static let house = 2

    /// 오늘의 할 일 8개: 공부 3(완료 1, 메모 1), 운동 2(완료 1), 집안일 2(긴 메모 1), 미분류 1.
    private static let todayItems: [Item] = [
      Item(title: "자료구조 과제 제출", category: study, isDone: true),
      Item(title: "운영체제 복습", category: study, memo: "3장 연습문제까지"),
      Item(title: "영어 단어 30개 외우기", category: study),
      Item(title: "스쿼트 5세트", category: workout, isDone: true),
      Item(title: "러닝 30분", category: workout),
      Item(
        title: "빨래 개기", category: house,
        memo: "건조대에 널어 둔 수건과 속옷부터 개고, 겨울 이불은 옷장 맨 위 칸에 넣기. 세탁 세제가 거의 떨어졌으니 마트에서 새로 사 오는 것도 잊지 않기."),
      Item(title: "분리수거", category: house),
      Item(title: "치과 예약 전화하기", category: nil),
    ]

    /// 이번 달 다른 날에 돌려 가며 넣는 하루치. 전부 완료, 일부 완료, 하나도 안 함이 섞인다.
    private static let dayScenarios: [[Item]] = [
      [
        Item(title: "알고리즘 문제 2개 풀기", category: study, isDone: true),
        Item(title: "스트레칭 20분", category: workout, isDone: true),
      ],
      [
        Item(title: "전공 책 5장 읽기", category: study, isDone: true),
        Item(title: "조깅 3km", category: workout, isDone: true),
        Item(title: "설거지", category: house),
        Item(title: "도서관 책 반납", category: nil),
      ],
      [Item(title: "팀 프로젝트 회의 준비", category: study)],
      [
        Item(title: "영어 스터디 발표 자료", category: study, isDone: true),
        Item(title: "수영 1시간", category: workout, isDone: true),
        Item(title: "화분 물 주기", category: house, isDone: true),
      ],
      [
        Item(title: "컴퓨터구조 퀴즈 대비", category: study),
        Item(title: "요가", category: workout),
        Item(title: "방 청소", category: house),
      ],
      [
        Item(title: "논문 초록 요약", category: study, isDone: true),
        Item(title: "장보기", category: nil),
      ],
      [
        Item(title: "네트워크 실습 보고서", category: study),
        Item(title: "푸시업 50개", category: workout, isDone: true),
        Item(title: "쓰레기 배출", category: house, isDone: true),
      ],
      [Item(title: "부모님께 안부 전화", category: nil, isDone: true)],
    ]

    /// 다음 달 날짜에 넣는 하루치. 아직 안 한 것만 있다.
    private static let nextMonthScenarios: [[Item]] = [
      [Item(title: "중간 발표 연습", category: study), Item(title: "마트 장보기", category: house)],
      [Item(title: "팀 프로젝트 회의 준비", category: study)],
      [
        Item(title: "컴퓨터구조 퀴즈 대비", category: study),
        Item(title: "요가", category: workout),
        Item(title: "방 청소", category: house),
      ],
    ]

    /// 다음 달에 할 일을 넣을 날(일 번호). 모든 달에 있는 날이다.
    private static let nextMonthDayNumbers = [4, 12, 21]

    /// 오늘 앞의 밀린 일. `overdueDays`의 날짜와 같은 차례로 하루에 하나씩 넣는다. 안 끝낸 것뿐이고, 하나는 메모가 있고 하나는 미분류다.
    private static let overdueScenarios: [[Item]] = [
      [Item(title: "전공 책 4장 요약", category: study, memo: "노트에 정리해서 스터디 모임에 공유하기")],
      [Item(title: "택배 반송 접수", category: nil)],
    ]

    // MARK: - 날짜 고르기

    /// 오늘이 든 달에서 오늘을 뺀, 할 일을 넣을 날. 오늘 앞뒤로 흩어 고르고, 그 달에 모자라면(1일이나 말일 근처) 가까운 날로 채운다.
    /// 그 달 날짜만 돌려주므로 1일에는 앞 날짜가 없고 말일에는 뒤 날짜가 없다. 오름차순이다.
    static func otherDays(inMonthOf today: CalendarDate) -> [CalendarDate] {
      let lastDay = CalendarDate(year: today.year, month: today.month + 1, day: 1).adding(days: -1).day
      let spread = [-9, -6, -4, -2, -1, 1, 2, 3, 5, 8, 12]
      var days = spread.map { today.day + $0 }.filter { (1...lastDay).contains($0) }
      let target = min(9, lastDay - 1)
      if days.count < target {
        let spare = (1...lastDay)
          .filter { $0 != today.day && !days.contains($0) }
          .sorted { (abs($0 - today.day), $0) < (abs($1 - today.day), $1) }
        days += spare.prefix(target - days.count)
      }
      return days.sorted().map { CalendarDate(year: today.year, month: today.month, day: $0) }
    }

    /// 다음 달에 할 일을 넣을 날. 12월이면 다음 해 1월이다.
    static func nextMonthDays(after today: CalendarDate) -> [CalendarDate] {
      nextMonthDayNumbers.map { CalendarDate(year: today.year, month: today.month + 1, day: $0) }
    }

    /// 안 끝낸 할 일을 넣을 지난 날: 어제와 사흘 전. 밀린 일 범위(`PastTodos.windowDays`) 안이다.
    /// 달이 바뀌어도 앞 달로 넘어간다(1일이면 앞 달 말일). `otherDays`와 겹쳐도 같은 날에 더 넣을 뿐이다.
    static func overdueDays(before today: CalendarDate) -> [CalendarDate] {
      [today.adding(days: -1), today.adding(days: -3)]
    }

    // MARK: - 넣기

    /// 저장소 상태는 보지 않고 데이터를 넣는다(조건은 `seedIfRequested`가 본다).
    /// 카테고리 → 루틴 → 할 일 순이다. 메모는 `update(from:to:)`, 완료는 `toggleDone`으로 넣는다.
    static func seed(service: TodoService, today: CalendarDate) async throws {
      let stamp = Date.now
      let categories = [
        TodoCategory(id: UUID(), name: "공부", color: "#56CCF2", sortOrder: 0, createdAt: stamp, updatedAt: stamp),
        TodoCategory(id: UUID(), name: "운동", color: "#6FCF97", sortOrder: 1, createdAt: stamp, updatedAt: stamp),
        TodoCategory(id: UUID(), name: "집안일", color: "#F2994A", sortOrder: 2, createdAt: stamp, updatedAt: stamp),
      ]
      for category in categories { try await service.save(category: category) }

      // 시작일이 오늘이라 오늘부터 후보로 뜬다(받아들이지 않는다). 주간 회고는 일요일(ISO 7)이다.
      let routines = [
        Routine(
          id: UUID(), title: "아침 스트레칭", memo: nil, categoryId: categories[workout].id,
          weekdays: [1, 2, 3, 4, 5, 6, 7], startDate: today, sortOrder: 0, isActive: true,
          createdAt: stamp, updatedAt: stamp),
        Routine(
          id: UUID(), title: "주간 회고", memo: nil, categoryId: nil,
          weekdays: [7], startDate: today, sortOrder: 1, isActive: true,
          createdAt: stamp, updatedAt: stamp),
      ]
      for routine in routines { try await service.save(routine: routine) }

      try await add(todayItems, on: today, categories: categories, service: service)
      for (index, day) in otherDays(inMonthOf: today).enumerated() {
        try await add(dayScenarios[index % dayScenarios.count], on: day, categories: categories, service: service)
      }
      for (index, day) in nextMonthDays(after: today).enumerated() {
        try await add(nextMonthScenarios[index], on: day, categories: categories, service: service)
      }
      for (index, day) in overdueDays(before: today).enumerated() {
        try await add(overdueScenarios[index], on: day, categories: categories, service: service)
      }
    }

    private static func add(
      _ items: [Item], on date: CalendarDate, categories: [TodoCategory], service: TodoService
    ) async throws {
      for item in items {
        let todo = try await service.addTodo(
          title: item.title, date: date, categoryId: item.category.map { categories[$0].id })
        if let memo = item.memo {
          var edited = todo
          edited.memo = memo
          try await service.update(from: todo, to: edited)
        }
        if item.isDone { try await service.toggleDone(todo.id) }
      }
    }
  }

  /// `-seedDemo` 실행 인자가 있으면 데이터를 넣을 때까지 바탕만 보이고, 끝난 뒤에 화면을 만든다.
  /// 화면이 처음 저장소를 읽는 것은 화면이 뜰 때(`RootView`의 `onChange(initial:)`)라 항상 시드 뒤다.
  private struct DemoSeedGate: ViewModifier {
    let environment: AppEnvironment
    @State private var isReady = false

    func body(content: Content) -> some View {
      let arguments = ProcessInfo.processInfo.arguments
      if isReady || environment.mode == .test || !DemoSeed.isRequested(in: arguments) {
        content
      } else {
        DesignTokens.Palette.canvas
          .ignoresSafeArea()
          .task { @MainActor in
            do {
              try await DemoSeed.seedIfRequested(
                arguments: arguments, store: environment.store, service: environment.service,
                // 격리 실행은 서버에 닿을 길이 없다(주소를 읽지 않고 요청도 나가지 않는다). 그 밖에는 저장된 주소가 있으면 넣지 않는다.
                hasServer: environment.mode != .isolated
                  && DemoSeed.isServerConfigured(defaults: SharedStoreLocation.userDefaults))
            } catch {
              // 시드 실패가 앱을 막지 않게 한다. 스크린샷용이라 로그만 남긴다.
              print("DemoSeed: 데모 데이터를 넣지 못했습니다: \(error)")
            }
            isReady = true
          }
      }
    }
  }

  extension View {
    /// `-seedDemo` 실행 인자가 있으면 서버 주소가 없고 저장소가 비었을 때 데모 데이터를 넣은 뒤에 이 화면을 보인다.
    func seedsDemoDataOnRequest(_ environment: AppEnvironment) -> some View {
      modifier(DemoSeedGate(environment: environment))
    }
  }
#endif
