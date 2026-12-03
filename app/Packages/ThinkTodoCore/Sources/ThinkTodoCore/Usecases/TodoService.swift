import Foundation

/// `TodoService`가 거절하는 입력. 계약 2장의 제약을 어기는 레코드는 저장소에 넣지 않는다.
public enum TodoServiceError: Error, Equatable, Sendable {
  /// 제목이 앞뒤 공백을 지운 뒤 1..200(UTF-16 단위)이 아니다.
  case invalidTitle
  /// 카테고리 이름이 앞뒤 공백을 지운 뒤 1..50(UTF-16 단위)이 아니다.
  case invalidCategoryName
  /// 색이 `#RRGGBB`(대문자 16진수)가 아니다.
  case invalidColor
  /// 요일이 비었거나, 1..7을 벗어났거나, 오름차순이 아니거나, 중복이 있다.
  case invalidWeekdays
  /// `isDone`과 `doneAt`이 어긋난다(완료면 `doneAt`이 있어야 하고, 아니면 없어야 한다).
  case inconsistentDoneState
  /// `deletedAt`이 있는 레코드를 저장하려 했다. 삭제는 `delete(...)`로만 한다.
  case cannotSetDeletedAt
  /// 없는 id이거나 이미 삭제되었다(삭제된 레코드는 수정할 수 없다).
  case notFound
  /// `reorder(ids:)`에 같은 id가 두 번 들어 있다.
  case duplicateIDs
  /// 루틴의 그 날짜를 이미 결정했다(받아들였거나 건너뛰었다, 받아들인 할 일이 삭제된 경우도 포함).
  case alreadyDecided
  /// 메모에 NUL(U+0000)이 들어 있다.
  case invalidMemo
  /// `sortOrder`가 32비트 정수 범위(-2147483648...2147483647)를 벗어났다.
  case invalidSortOrder
  /// 달력 날짜의 연도가 0001~9999를 벗어났다.
  case invalidDate
  /// 호출자가 넘긴 시각(`doneAt`, 새로 만드는 레코드의 `createdAt`)의 연도가 0001~9999를 벗어났거나 유한하지 않다.
  case invalidTimestamp
}

/// 화면이 부르는 조작. 모든 변경은 `updatedAt = max(now, 이전 updatedAt + 1ms)`로 올려 저장한다(계약 6장 1번).
///
/// 같은 `TodoService`(복사본 포함)의 쓰기 호출은 한 번에 하나씩 실행한다. 읽고 고쳐 쓰는 사이에 같은
/// 서비스의 다른 호출이 끼어들면 연타한 토글 같은 것이 사라지기 때문이다. 서비스 밖(동기화의 `mergeRemote`)과의
/// 경쟁은 저장소의 `saveLocal` 규칙(삭제 표시 보호, `updatedAt` 올림)이 막는다.
public struct TodoService: Sendable {
  private let store: any LocalStore
  private let now: @Sendable () -> Date
  private let gate = AsyncGate()

  public init(store: any LocalStore, now: @escaping @Sendable () -> Date = { .now }) {
    self.store = store
    self.now = now
  }

  // MARK: - 할 일

  public func addTodo(title: String, date: CalendarDate, categoryId: UUID?) async throws -> Todo {
    let title = try Validation.title(title)
    try Validation.date(date)
    return try await serialized {
      let all = try await store.fetchAll()
      let stamp = LocalClock.bumped(now: now(), after: nil)
      let todo = Todo(
        id: UUID(), date: date, title: title, memo: nil, categoryId: categoryId, isDone: false, doneAt: nil,
        sortOrder: Self.nextSortOrder(in: all.todos, date: date, categoryId: categoryId),
        routineId: nil, createdAt: stamp, updatedAt: stamp)
      try await store.saveLocal(ChangeSet(todos: [todo]))
      return todo
    }
  }

  /// 제목, 메모, 카테고리, 날짜, 순서, 완료 상태를 `todo`의 값으로 바꾼다. `id`와 `createdAt`은 저장된 것을 지킨다.
  public func update(_ todo: Todo) async throws {
    let title = try Validation.title(todo.title)
    try Validation.doneState(isDone: todo.isDone, doneAt: todo.doneAt)
    guard todo.deletedAt == nil else { throw TodoServiceError.cannotSetDeletedAt }
    try Validation.memo(todo.memo)
    try Validation.date(todo.date)
    try Validation.sortOrder(todo.sortOrder)
    if let doneAt = todo.doneAt { try Validation.timestamp(doneAt) }
    try await serialized {
      let stored = try Self.liveTodo(todo.id, in: try await store.fetchAll())
      let next = Todo(
        id: stored.id, date: todo.date, title: title, memo: todo.memo, categoryId: todo.categoryId,
        isDone: todo.isDone, doneAt: todo.doneAt.map(ContractCoding.truncatedToMillis), sortOrder: todo.sortOrder,
        routineId: todo.routineId, createdAt: stored.createdAt,
        updatedAt: LocalClock.bumped(now: now(), after: stored.updatedAt))
      try await store.saveLocal(ChangeSet(todos: [next]))
    }
  }

  /// 상세 화면의 저장: `original`(화면을 열 때의 값)에서 `edited`로 바뀐 제목, 메모, 카테고리만 방금 읽은 저장된 레코드에 반영한다.
  /// 완료, 날짜, 순서처럼 건드리지 않은 필드는 저장된 값을 지킨다(그 사이 다른 기기의 변경이 동기화로 들어왔을 수 있다).
  /// 바뀐 필드만 검사한다. 세 필드 모두 `original`과 같거나 저장된 레코드가 이미 그 값이면 아무것도 쓰지 않는다.
  /// 쓰면 `true`. 삭제되었거나 없는 id면 `notFound`다(삭제된 것을 되살리지 않는다). `edited.id`는 보지 않고 `original.id`를 쓴다.
  @discardableResult
  public func update(from original: Todo, to edited: Todo) async throws -> Bool {
    let titleChanged = edited.title != original.title
    let memoChanged = edited.memo != original.memo
    let categoryChanged = edited.categoryId != original.categoryId
    // 앞뒤 공백만 달라진 것은 바뀐 것으로 치지 않는다(그 사이 들어온 다른 기기의 제목을 원래 제목으로 덮지 않게).
    let title = titleChanged ? try Validation.title(edited.title) : nil
    let appliedTitle = title == original.title ? nil : title
    if memoChanged { try Validation.memo(edited.memo) }
    return try await serialized {
      var todo = try Self.liveTodo(original.id, in: try await store.fetchAll())
      let stored = todo
      if let appliedTitle { todo.title = appliedTitle }
      if memoChanged { todo.memo = edited.memo }
      if categoryChanged { todo.categoryId = edited.categoryId }
      guard todo != stored else { return false }
      todo.updatedAt = LocalClock.bumped(now: now(), after: stored.updatedAt)
      try await store.saveLocal(ChangeSet(todos: [todo]))
      return true
    }
  }

  public func toggleDone(_ id: UUID) async throws {
    try await serialized {
      var todo = try Self.liveTodo(id, in: try await store.fetchAll())
      let current = now()
      if todo.isDone {
        todo.isDone = false
        todo.doneAt = nil
      } else {
        todo.isDone = true
        todo.doneAt = ContractCoding.truncatedToMillis(current)
      }
      todo.updatedAt = LocalClock.bumped(now: current, after: todo.updatedAt)
      try await store.saveLocal(ChangeSet(todos: [todo]))
    }
  }

  /// 할 일을 다른 날짜로 옮긴다(복사가 아니다). 도착한 날의 같은 카테고리 맨 뒤에 놓는다.
  /// 같은 날짜로 옮기면 아무것도 바꾸지 않는다.
  public func postpone(_ id: UUID, to date: CalendarDate) async throws {
    try Validation.date(date)
    try await serialized {
      let all = try await store.fetchAll()
      var todo = try Self.liveTodo(id, in: all)
      guard todo.date != date else { return }
      todo.date = date
      todo.sortOrder = Self.nextSortOrder(in: all.todos, date: date, categoryId: todo.categoryId, excluding: id)
      todo.updatedAt = LocalClock.bumped(now: now(), after: todo.updatedAt)
      try await store.saveLocal(ChangeSet(todos: [todo]))
    }
  }

  public func delete(todo id: UUID) async throws {
    try await serialized {
      guard let stored = try await store.fetchAll().todos.first(where: { $0.id == id }) else {
        throw TodoServiceError.notFound
      }
      guard stored.deletedAt == nil else { return }
      try await store.saveLocal(ChangeSet(todos: [tombstone(of: stored)]))
    }
  }

  /// `ids` 순서대로 `sortOrder`를 0, 1, 2...로 매긴다. 자리가 바뀐 것만 저장한다.
  /// 한 그룹(같은 날짜·카테고리)의 전체 순서를 넘기는 용도다. 하나라도 없거나 삭제된 id면 아무것도 바꾸지 않는다.
  public func reorder(ids: [UUID]) async throws {
    guard Set(ids).count == ids.count else { throw TodoServiceError.duplicateIDs }
    try await serialized {
      let all = try await store.fetchAll()
      let current = now()
      var changed: [Todo] = []
      for (position, id) in ids.enumerated() {
        var todo = try Self.liveTodo(id, in: all)
        guard todo.sortOrder != position else { continue }
        todo.sortOrder = position
        todo.updatedAt = LocalClock.bumped(now: current, after: todo.updatedAt)
        changed.append(todo)
      }
      guard !changed.isEmpty else { return }
      try await store.saveLocal(ChangeSet(todos: changed))
    }
  }

  // MARK: - 루틴 후보

  /// 후보를 그 날짜의 할 일로 받아들인다. id는 (루틴, 날짜)로 정해지므로(계약 3장) 두 번 불러도 하나다.
  /// 이미 받아들였으면 그 할 일을 그대로 돌려주고, 건너뛰었거나 받아들인 할 일이 삭제되었다면 `alreadyDecided`.
  /// 후보 조건(요일, 시작일, 활성)은 검사하지 않는다. 화면이 후보로 보여 준 것만 넘기는 것이 전제다.
  @discardableResult
  public func accept(routine: Routine, on date: CalendarDate) async throws -> Todo {
    let title = try Validation.title(routine.title)
    try Validation.memo(routine.memo)
    try Validation.date(date)
    return try await serialized {
      let all = try await store.fetchAll()
      let todoID = DeterministicID.routineTodo(routineId: routine.id, date: date)
      let skipID = DeterministicID.routineSkip(routineId: routine.id, date: date)
      if let existing = all.todos.first(where: { $0.id == todoID }) {
        guard existing.deletedAt == nil else { throw TodoServiceError.alreadyDecided }
        return existing
      }
      guard !all.routineSkips.contains(where: { $0.id == skipID }) else { throw TodoServiceError.alreadyDecided }

      let stamp = LocalClock.bumped(now: now(), after: nil)
      let todo = Todo(
        id: todoID, date: date, title: title, memo: routine.memo, categoryId: routine.categoryId, isDone: false,
        doneAt: nil, sortOrder: Self.nextSortOrder(in: all.todos, date: date, categoryId: routine.categoryId),
        routineId: routine.id, createdAt: stamp, updatedAt: stamp)
      try await store.saveLocal(ChangeSet(todos: [todo]))
      return todo
    }
  }

  /// 후보를 그 날짜에는 하지 않기로 한다. 두 번 불러도 하나다. 이미 받아들였다면 `alreadyDecided`.
  public func skip(routine: Routine, on date: CalendarDate) async throws {
    try Validation.date(date)
    try await serialized {
      let all = try await store.fetchAll()
      let todoID = DeterministicID.routineTodo(routineId: routine.id, date: date)
      let skipID = DeterministicID.routineSkip(routineId: routine.id, date: date)
      guard !all.todos.contains(where: { $0.id == todoID }) else { throw TodoServiceError.alreadyDecided }
      guard !all.routineSkips.contains(where: { $0.id == skipID }) else { return }

      let stamp = LocalClock.bumped(now: now(), after: nil)
      let skip = RoutineSkip(
        id: skipID, routineId: routine.id, date: date, createdAt: stamp, updatedAt: stamp)
      try await store.saveLocal(ChangeSet(routineSkips: [skip]))
    }
  }

  // MARK: - 카테고리, 루틴

  /// 없으면 만들고, 있으면 `category`의 값으로 바꾼다(`createdAt`은 처음 저장한 값을 지킨다). 삭제된 id는 `notFound`.
  public func save(category: Category) async throws {
    let name = try Validation.categoryName(category.name)
    try Validation.color(category.color)
    guard category.deletedAt == nil else { throw TodoServiceError.cannotSetDeletedAt }
    try Validation.sortOrder(category.sortOrder)
    try await serialized {
      let stored = try await store.fetchAll().categories.first { $0.id == category.id }
      if let stored, stored.deletedAt != nil { throw TodoServiceError.notFound }
      if stored == nil { try Validation.timestamp(category.createdAt) }
      let next = Category(
        id: category.id, name: name, color: category.color, sortOrder: category.sortOrder,
        createdAt: stored?.createdAt ?? ContractCoding.truncatedToMillis(category.createdAt),
        updatedAt: LocalClock.bumped(now: now(), after: stored?.updatedAt))
      try await store.saveLocal(ChangeSet(categories: [next]))
    }
  }

  /// 카테고리 편집 화면의 저장: `original`(화면을 열 때의 값)에서 `edited`로 바뀐 이름, 색만 방금 읽은 저장된 레코드에 반영한다.
  /// 순서처럼 건드리지 않은 필드는 저장된 값을 지킨다(그 사이 다른 기기의 변경이 동기화로 들어왔을 수 있다).
  /// 바뀐 필드만 검사한다. 두 필드 모두 `original`과 같거나 저장된 레코드가 이미 그 값이면 아무것도 쓰지 않는다.
  /// 쓰면 `true`. 삭제되었거나 없는 id면 `notFound`다(삭제된 것을 되살리지 않는다). `edited.id`는 보지 않고 `original.id`를 쓴다.
  @discardableResult
  public func update(from original: Category, to edited: Category) async throws -> Bool {
    let nameChanged = edited.name != original.name
    let colorChanged = edited.color != original.color
    // 앞뒤 공백만 달라진 것은 바뀐 것으로 치지 않는다(그 사이 들어온 다른 기기의 이름을 원래 이름으로 덮지 않게).
    let name = nameChanged ? try Validation.categoryName(edited.name) : nil
    let appliedName = name == original.name ? nil : name
    if colorChanged { try Validation.color(edited.color) }
    return try await serialized {
      var category = try Self.liveCategory(original.id, in: try await store.fetchAll())
      let stored = category
      if let appliedName { category.name = appliedName }
      if colorChanged { category.color = edited.color }
      guard category != stored else { return false }
      category.updatedAt = LocalClock.bumped(now: now(), after: stored.updatedAt)
      try await store.saveLocal(ChangeSet(categories: [category]))
      return true
    }
  }

  /// 카테고리만 지운다. 그 카테고리의 할 일은 건드리지 않고, 화면에서는 미분류로 보인다.
  public func delete(category id: UUID) async throws {
    try await serialized {
      guard let stored = try await store.fetchAll().categories.first(where: { $0.id == id }) else {
        throw TodoServiceError.notFound
      }
      guard stored.deletedAt == nil else { return }
      try await store.saveLocal(ChangeSet(categories: [tombstone(of: stored)]))
    }
  }

  /// 없으면 만들고, 있으면 `routine`의 값으로 바꾼다(`createdAt`은 처음 저장한 값을 지킨다). 삭제된 id는 `notFound`.
  public func save(routine: Routine) async throws {
    let title = try Validation.title(routine.title)
    try Validation.weekdays(routine.weekdays)
    guard routine.deletedAt == nil else { throw TodoServiceError.cannotSetDeletedAt }
    try Validation.memo(routine.memo)
    try Validation.date(routine.startDate)
    try Validation.sortOrder(routine.sortOrder)
    try await serialized {
      let stored = try await store.fetchAll().routines.first { $0.id == routine.id }
      if let stored, stored.deletedAt != nil { throw TodoServiceError.notFound }
      if stored == nil { try Validation.timestamp(routine.createdAt) }
      let next = Routine(
        id: routine.id, title: title, memo: routine.memo, categoryId: routine.categoryId,
        weekdays: routine.weekdays, startDate: routine.startDate, sortOrder: routine.sortOrder,
        isActive: routine.isActive,
        createdAt: stored?.createdAt ?? ContractCoding.truncatedToMillis(routine.createdAt),
        updatedAt: LocalClock.bumped(now: now(), after: stored?.updatedAt))
      try await store.saveLocal(ChangeSet(routines: [next]))
    }
  }

  /// 루틴 편집 화면의 저장: `original`(화면을 열 때의 값)에서 `edited`로 바뀐 제목, 메모, 카테고리, 요일, 시작일, 켜기/끄기만
  /// 방금 읽은 저장된 레코드에 반영한다. 순서처럼 건드리지 않은 필드는 저장된 값을 지킨다(그 사이 다른 기기의 변경이 들어왔을 수 있다).
  /// 바뀐 필드만 검사한다. 여섯 필드 모두 `original`과 같거나 저장된 레코드가 이미 그 값이면 아무것도 쓰지 않는다.
  /// 쓰면 `true`. 삭제되었거나 없는 id면 `notFound`다(삭제된 것을 되살리지 않는다). `edited.id`는 보지 않고 `original.id`를 쓴다.
  @discardableResult
  public func update(from original: Routine, to edited: Routine) async throws -> Bool {
    let titleChanged = edited.title != original.title
    let memoChanged = edited.memo != original.memo
    let categoryChanged = edited.categoryId != original.categoryId
    let weekdaysChanged = edited.weekdays != original.weekdays
    let startDateChanged = edited.startDate != original.startDate
    let isActiveChanged = edited.isActive != original.isActive
    // 앞뒤 공백만 달라진 것은 바뀐 것으로 치지 않는다(그 사이 들어온 다른 기기의 제목을 원래 제목으로 덮지 않게).
    let title = titleChanged ? try Validation.title(edited.title) : nil
    let appliedTitle = title == original.title ? nil : title
    if memoChanged { try Validation.memo(edited.memo) }
    if weekdaysChanged { try Validation.weekdays(edited.weekdays) }
    if startDateChanged { try Validation.date(edited.startDate) }
    return try await serialized {
      var routine = try Self.liveRoutine(original.id, in: try await store.fetchAll())
      let stored = routine
      if let appliedTitle { routine.title = appliedTitle }
      if memoChanged { routine.memo = edited.memo }
      if categoryChanged { routine.categoryId = edited.categoryId }
      if weekdaysChanged { routine.weekdays = edited.weekdays }
      if startDateChanged { routine.startDate = edited.startDate }
      if isActiveChanged { routine.isActive = edited.isActive }
      guard routine != stored else { return false }
      routine.updatedAt = LocalClock.bumped(now: now(), after: stored.updatedAt)
      try await store.saveLocal(ChangeSet(routines: [routine]))
      return true
    }
  }

  /// 루틴만 지운다. 이미 받아들인 할 일은 그대로 남는다.
  public func delete(routine id: UUID) async throws {
    try await serialized {
      guard let stored = try await store.fetchAll().routines.first(where: { $0.id == id }) else {
        throw TodoServiceError.notFound
      }
      guard stored.deletedAt == nil else { return }
      try await store.saveLocal(ChangeSet(routines: [tombstone(of: stored)]))
    }
  }

  // MARK: - 화면 데이터

  public func day(_ date: CalendarDate) async throws -> DaySnapshot {
    let all = try await store.fetchAll()
    return DaySnapshot.make(
      date: date, categories: all.categories, todos: all.todos, routines: all.routines, skips: all.routineSkips)
  }

  /// 기준 날짜 앞 `days`일(기본 `PastTodos.windowDays`)의 할 일. 끝낸 것도 포함하고 삭제 표시된 것은 뺀다.
  /// 순서와 카테고리 판정은 `PastTodos.make`를 본다.
  public func pastTodos(before reference: CalendarDate, days: Int = PastTodos.windowDays) async throws -> [PastTodo] {
    let all = try await store.fetchAll()
    return PastTodos.make(reference: reference, days: days, categories: all.categories, todos: all.todos)
  }

  /// 하루 화면에 필요한 세 가지(그날, 카테고리, 지난 할 일)를 한 번에 읽는다. 결과는 `day(_:)`, `categories()`,
  /// `pastTodos(before:days:)`를 따로 부른 것과 같지만 모든 할 일을 읽지 않고 필요한 것만 읽는다.
  /// `pastDays`가 nil이면 지난 할 일은 읽지 않고 `past`는 비어 있다.
  ///
  /// 읽는 할 일: 그날과 지난 범위의 날짜에 속한 것, 그리고 살아 있는 루틴이 그날 만들 할 일의 결정적 id.
  /// 루틴 후보 판정은 그 id의 할 일이 있는지만 본다(삭제됐거나 다른 날로 미뤄진 것도 결정한 것으로 센다).
  /// 미룬 것은 날짜로 찾을 수 없어 id로 읽는다.
  public func dayView(_ date: CalendarDate, pastDays: Int?) async throws -> DayView {
    let reference = try await store.fetchReference()
    let routineTodoIDs = reference.routines
      .filter { $0.deletedAt == nil }
      .map { DeterministicID.routineTodo(routineId: $0.id, date: date) }
    var dates = [date]
    if let pastDays, pastDays > 0 { dates += (1...pastDays).map { date.adding(days: -$0) } }
    let todos = try await store.fetchTodos(dates: dates, ids: routineTodoIDs)

    return DayView(
      snapshot: DaySnapshot.make(
        date: date, categories: reference.categories, todos: todos,
        routines: reference.routines, skips: reference.routineSkips),
      categories: Self.liveInOrder(reference.categories),
      past: pastDays.map {
        PastTodos.make(reference: date, days: $0, categories: reference.categories, todos: todos)
      } ?? [])
  }

  /// 삭제되지 않은 카테고리 전부. `sortOrder`, `createdAt`, `id` 순이다(`DaySnapshot.make`와 같은 규칙).
  public func categories() async throws -> [Category] {
    Self.liveInOrder(try await store.fetchAll().categories)
  }

  /// 삭제되지 않은 카테고리를 `categories()`의 순서로 돌려준다. 같은 순서가 필요한 조회(`monthProgress`)와 나눠 쓴다.
  private static func liveInOrder(_ categories: [Category]) -> [Category] {
    categories
      .filter { $0.deletedAt == nil }
      .sorted { ($0.sortOrder, $0.createdAt, $0.id.uuidString) < ($1.sortOrder, $1.createdAt, $1.id.uuidString) }
  }

  /// 삭제되지 않은 루틴 전부(꺼 둔 것도 포함). `sortOrder`, `createdAt`, `id` 순이다.
  public func routines() async throws -> [Routine] {
    try await store.fetchAll().routines
      .filter { $0.deletedAt == nil }
      .sorted { ($0.sortOrder, $0.createdAt, $0.id.uuidString) < ($1.sortOrder, $1.createdAt, $1.id.uuidString) }
  }

  /// 그 달에 할 일이 하나라도 있는 날짜별 진행. 루틴 후보와 삭제된 할 일은 세지 않는다.
  /// 삭제된 카테고리와 아직 안 올라와 모르는 카테고리의 완료는 미분류(`colorHex == nil`)로 합친다(`DaySnapshot.make`와 같다).
  public func monthProgress(year: Int, month: Int) async throws -> [CalendarDate: DayProgress] {
    let all = try await store.fetchAll()
    let categories = Self.liveInOrder(all.categories)
    let rankByID = Dictionary(uniqueKeysWithValues: categories.enumerated().map { ($1.id, $0) })

    let monthTodos = all.todos.filter { $0.deletedAt == nil && $0.date.year == year && $0.date.month == month }
    return Dictionary(grouping: monthTodos, by: \.date).mapValues { todos in
      // 카테고리 순번별 완료 수. 순번이 없으면(미분류, 삭제됨, 모름) nil 칸에 모은다.
      let doneByRank = Dictionary(
        grouping: todos.filter(\.isDone), by: { todo in todo.categoryId.flatMap { rankByID[$0] } })
      var segments = categories.indices.compactMap { rank in
        doneByRank[rank].map { DayProgress.Segment(colorHex: categories[rank].color, done: $0.count) }
      }
      if let uncategorized = doneByRank[nil] {
        segments.append(DayProgress.Segment(colorHex: nil, done: uncategorized.count))
      }
      return DayProgress(total: todos.count, segments: segments)
    }
  }

  // MARK: - 내부

  /// 삭제 표시한 사본. `deletedAt`과 `updatedAt`은 같은 값이다.
  private func tombstone<R: SyncRecord>(of record: R) -> R {
    var copy = record
    let stamp = LocalClock.bumped(now: now(), after: record.updatedAt)
    copy.updatedAt = stamp
    copy.deletedAt = stamp
    return copy
  }

  private static func liveTodo(_ id: UUID, in all: ChangeSet) throws -> Todo {
    guard let todo = all.todos.first(where: { $0.id == id }), todo.deletedAt == nil else {
      throw TodoServiceError.notFound
    }
    return todo
  }

  private static func liveCategory(_ id: UUID, in all: ChangeSet) throws -> Category {
    guard let category = all.categories.first(where: { $0.id == id }), category.deletedAt == nil else {
      throw TodoServiceError.notFound
    }
    return category
  }

  private static func liveRoutine(_ id: UUID, in all: ChangeSet) throws -> Routine {
    guard let routine = all.routines.first(where: { $0.id == id }), routine.deletedAt == nil else {
      throw TodoServiceError.notFound
    }
    return routine
  }

  /// 그 날짜·카테고리에서 살아 있는 할 일의 가장 큰 `sortOrder` + 1. 없으면 0.
  /// 서버가 받는 32비트 정수 범위를 넘기지 않는다(이미 최댓값이면 그대로 둔다).
  private static func nextSortOrder(
    in todos: [Todo], date: CalendarDate, categoryId: UUID?, excluding excluded: UUID? = nil
  ) -> Int {
    let largest = todos
      .filter { $0.deletedAt == nil && $0.date == date && $0.categoryId == categoryId && $0.id != excluded }
      .map(\.sortOrder).max()
    guard let largest else { return 0 }
    return largest >= Int(Int32.max) ? Int(Int32.max) : max(largest + 1, Int(Int32.min))
  }

  private func serialized<T>(_ body: () async throws -> T) async throws -> T {
    await gate.acquire()
    do {
      let result = try await body()
      await gate.release()
      return result
    } catch {
      await gate.release()
      throw error
    }
  }
}

/// 입력 검사. 제약은 계약 2장이고, 길이는 가장 엄격한 UTF-16 단위로 센다.
private enum Validation {
  /// 계약 1장: 문자열에는 NUL(U+0000)을 넣지 않는다. UTF-8에서 0 바이트는 NUL뿐이다.
  /// (짝 없는 서로게이트는 Swift `String`이 담을 수 없어 따로 검사하지 않는다.)
  private static func containsNUL(_ value: String) -> Bool {
    value.utf8.contains(0)
  }

  static func title(_ raw: String) throws -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (1...200).contains(trimmed.utf16.count), !containsNUL(trimmed) else { throw TodoServiceError.invalidTitle }
    return trimmed
  }

  static func categoryName(_ raw: String) throws -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (1...50).contains(trimmed.utf16.count), !containsNUL(trimmed) else {
      throw TodoServiceError.invalidCategoryName
    }
    return trimmed
  }

  static func memo(_ value: String?) throws {
    if let value, containsNUL(value) { throw TodoServiceError.invalidMemo }
  }

  /// 서버는 `sortOrder`를 32비트 정수로 받는다. 음수는 허용한다.
  static func sortOrder(_ value: Int) throws {
    guard Int32(exactly: value) != nil else { throw TodoServiceError.invalidSortOrder }
  }

  static func date(_ value: CalendarDate) throws {
    guard value.isInContractRange else { throw TodoServiceError.invalidDate }
  }

  /// 인코더가 문자열로 낼 수 있는 시각(`ContractCoding`과 같은 검사)이어야 한다.
  static func timestamp(_ value: Date) throws {
    guard ContractCoding.isInContractRange(value) else { throw TodoServiceError.invalidTimestamp }
  }

  static func color(_ value: String) throws {
    let bytes = Array(value.utf8)
    let isHex = { (byte: UInt8) in (0x30...0x39).contains(byte) || (0x41...0x46).contains(byte) }
    guard bytes.count == 7, bytes[0] == UInt8(ascii: "#"), bytes.dropFirst().allSatisfy(isHex) else {
      throw TodoServiceError.invalidColor
    }
  }

  static func weekdays(_ values: [Int]) throws {
    let ascending = zip(values, values.dropFirst()).allSatisfy { $0 < $1 }
    guard !values.isEmpty, values.allSatisfy({ (1...7).contains($0) }), ascending else {
      throw TodoServiceError.invalidWeekdays
    }
  }

  static func doneState(isDone: Bool, doneAt: Date?) throws {
    guard isDone == (doneAt != nil) else { throw TodoServiceError.inconsistentDoneState }
  }
}

/// 한 번에 하나만 들어가는 비동기 잠금. actor 메서드는 `await`에서 다른 호출이 끼어들 수 있어(재진입)
/// 그냥 actor로는 "읽고 고쳐 쓰는" 구간을 묶지 못한다. 기다리는 호출은 들어온 순서대로 깨운다.
private actor AsyncGate {
  private var isLocked = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func acquire() async {
    if !isLocked {
      isLocked = true
      return
    }
    await withCheckedContinuation { waiters.append($0) }
  }

  func release() {
    if waiters.isEmpty {
      isLocked = false
    } else {
      waiters.removeFirst().resume()  // 잠금을 다음 호출에 그대로 넘긴다
    }
  }
}
