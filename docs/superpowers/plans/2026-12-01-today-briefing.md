# 오늘 브리핑 페이지 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 오늘 탭을 "밀린 일 / 오늘 남은 일 / 끝낸 일" 브리핑 페이지로 바꾸고, 할 일 추가를 `+` 버튼이 여는 빠른 메모 하나로 합친다(iOS, 맥).

**Architecture:** 코어 패키지가 지난 14일의 할 일을 카테고리와 함께 돌려준다. 앱의 `DayViewModel`(오늘 모델만)이 그것과 "자리에 남길 id 묶음"을 들고, 순수 계산 `TodayBriefing`이 스냅샷·지난 할 일·묶음으로 섹션과 문장을 만든다. 오늘 탭은 새 목록 뷰 `TodayBriefingList`를 쓰고 `DayListView`는 달력 전용으로 남는다. 빠른 메모는 iOS 시트와 맥 팝오버(또는 시트)가 같은 본문을 쓰고, 여는 일과 요청 값 끄기는 각 루트(`PhoneRoot`, `MacRoot`)가 한다.

**Tech Stack:** Swift 6, SwiftUI, SwiftData, Swift Testing, XcodeGen(`app/project.yml`), 로컬 패키지 `app/Packages/ThinkTodoCore`.

**Spec:** `docs/superpowers/specs/2026-12-01-today-briefing-design.md` (구현자는 이 계획과 함께 읽는다. 문구·규칙의 근거는 설계 문서다.)

## Global Constraints

- 기준 커밋: `main`의 이 계획 커밋 위에서 시작한다. 작업 브랜치 `claude/apply-design-3af838`은 낡았으므로 먼저 `main`에 맞춘다.
- 병합과 push는 하지 않는다. 커밋 메시지에 `Co-Authored-By`나 "Generated with" 줄을 넣지 않는다.
- 새 색·간격·글꼴을 만들지 않는다. `DesignTokens`의 기존 값만 쓴다. 맥 크기는 `DesignTokens.Density`의 포인터 값.
- 글자를 보이는 동작은 편집·완료·미루기뿐이다(테스트 `onlyThreeActionsShowTitle`). 그 밖의 동작은 `IconButton` + `AppAction`.
- `DayListView`에 모드를 더하지 않는다. `TodoRow`는 고치지 않는다. 달력 탭의 동작은 Task 6의 상세 미루기 한 가지만 바뀐다. 달력의 `DayListView` 행 스와이프 미루기는 지금처럼 "그 날짜+1"이다(건드리지 않는다).
- 밀린 일 범위 14일은 코어의 상수 한 곳(`PastTodos.windowDays`)에만 둔다.
- 순수 판단 함수와 그 테스트는 `#if os(iOS)` 밖에 둔다(앱 테스트는 맥에서 돈다).
- 맥 앱을 직접 띄워 확인하지 않는다(키체인). 맥은 `xcodebuild test`와 빌드까지, 화면 확인은 iOS 시뮬레이터에서 `-ThinkTodoIsolated -seedDemo`와 `-gallery`로 한다.
- 비밀값(.env, API 키)을 읽거나 문서·로그에 옮기지 않는다.
- 테스트 명령(각 Task의 "실행"은 이것을 가리킨다):
  - 코어: `cd /Users/think_muk/Desktop/26-2/think_todo/app/Packages/ThinkTodoCore && swift test 2>&1 | tail -30` (가끔 SIGSEGV로 죽는 알려진 문제가 있다. 죽으면 한 번 더 돌린다.)
  - 앱(맥): `cd /Users/think_muk/Desktop/26-2/think_todo/app && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -scheme ThinkTodo -destination 'platform=macOS' 2>&1 | grep -E "Test run with|TEST (SUCCEEDED|FAILED)|error: .*\.swift"`
  - iOS 빌드: `cd /Users/think_muk/Desktop/26-2/think_todo/app && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild build -scheme ThinkTodo -destination 'platform=iOS Simulator,id=19B255A8-0AAB-4BF9-A686-FFE3EDD39B1E' 2>&1 | tail -5`

## Review Focus

1. **체크를 두 번 누른 행**: 체크했다가 바로 되돌린 행이 "끝낸 일"로 튀거나 사라지지 않고 원래 섹션에 미완료로 남아야 한다. → Task 2, Task 3 테스트.
2. **맥에서 다른 섹션에 있을 때 온 딥링크·⌘N, 그리고 두 번째 요청**: 오늘로 옮기고 열려야 하며, 요청 값이 꺼져 두 번째도 열려야 한다. → Task 8 테스트.
3. **빠른 메모가 떠 있는 동안의 저장 실패**: 목록의 오류 알림이 겹쳐 뜨지 않고(시트·팝오버가 직접 알림), 적던 글이 남아야 한다. iOS와 맥 모두. → Task 7, Task 8.
4. **자정을 넘긴 채 열려 있는 화면**: 오늘이 바뀌면 어제의 안 끝낸 일이 밀린 일로 나타나고, 자리에 남겨 둔 묶음이 비워져야 한다. → Task 3 테스트.
5. **밀린 일 행에서 연 상세**: 편집·삭제·미루기·완료 전환이 오늘 행과 같게 동작하고, 체크해도 상세가 닫히지 않으며, "오늘로" 옮긴 뒤에는 닫혀야 한다. → Task 3, Task 6 테스트와 Task 9 화면 확인.

## 설계자가 계획에서 정한 것 (설계 문서와 달라진 점)

- 코어의 지난 할 일 조회는 **끝낸 것도 포함해** 돌려준다. 끝낸 것을 거르는 일은 앱의 `TodayBriefing.make`가 한다. 이유: 체크 직후 `load()`가 다시 읽어도 행과 `todo(id:)`가 남아야 4.5(자리에 남기기, 상세가 닫히지 않음)가 지켜진다.
- "자리에 남길 id 묶음"은 뷰가 아니라 `DayViewModel`이 든다(저장하지 않음). 상세 화면에서 체크해도 같은 경로를 타게 하기 위해서다.
- 펼친 "끝낸 일"에서 체크를 푼 행도 그 자리에 남는다(같은 규칙의 반대 방향).
- 요청 값(`addFocusRequest`)은 `ThinkTodoApp`이 들고 `RootView`에 바인딩으로 넘긴다(⌘N이 닿게).

## File Structure

| 파일                                                                                                          | 일                                 |
| ------------------------------------------------------------------------------------------------------------- | ---------------------------------- |
| Create `app/Packages/ThinkTodoCore/Sources/ThinkTodoCore/Day/PastTodos.swift`                                 | `PastTodo`, `PastTodos.make`, 상수 |
| Modify `…/ThinkTodoCore/…/TodoService.swift`                                                                  | `pastTodos(before:days:)`          |
| Create `app/ThinkTodo/Day/TodayBriefing.swift`                                                                | 섹션·개수·문장 순수 계산           |
| Create `app/ThinkTodo/Day/PostponePlan.swift`                                                                 | 미루기 대상 날짜 순수 계산         |
| Modify `app/ThinkTodo/Day/DayViewModel.swift`, `app/ThinkTodo/Views/AppScreens.swift`                         | 지난 할 일, 묶음                   |
| Create `app/ThinkTodo/Components/BriefingMessageCard.swift`, `StatusSectionHeader.swift`, `BriefingRow.swift` | 새 컴포넌트 3개                    |
| Modify `app/ThinkTodo/Components/ComponentGallery.swift`, `AppAction.swift`                                   | 갤러리 섹션, `.postponeToday`      |
| Create `app/ThinkTodo/Day/TodayBriefingList.swift`                                                            | 오늘 탭 목록                       |
| Modify `app/ThinkTodo/Views/TodayScreen.swift`                                                                | 머리 `+`, 목록 교체                |
| Modify `app/ThinkTodo/Day/PostponeMenu.swift`, `TodoDetailView.swift`                                         | 지난 날짜 미루기                   |
| Create `app/ThinkTodo/Day/QuickMemoPresentation.swift`, `QuickMemoForm.swift`; Modify `QuickMemoSheet.swift`  | 닫힘 규칙, 공용 본문               |
| Modify `PhoneRoot.swift`, `MacRoot.swift`, `RootView.swift`, `ThinkTodoApp.swift`, `AppDeepLink.swift`        | 여는 곳, 요청 값, ⌘N               |
| Modify `app/ThinkTodo/DemoSeed.swift`                                                                         | 지난 날짜 미완료 데모              |

새 파일을 만든 뒤에는 `xcodegen generate`를 돌린다(테스트 명령에 들어 있다).

---

### Task 1: 코어 — 지난 할 일 조회

**Files:**

- Create: `app/Packages/ThinkTodoCore/Sources/ThinkTodoCore/Day/PastTodos.swift`
- Modify: `app/Packages/ThinkTodoCore/Sources/ThinkTodoCore/…/TodoService.swift` (`day(_:)` 옆)
- Test: `app/Packages/ThinkTodoCore/Tests/ThinkTodoCoreTests/PastTodosTests.swift`, `TodoServiceTests.swift`

**Interfaces:**

- Consumes: `DaySnapshot.make`의 정렬 키 `(sortOrder, createdAt, id.uuidString)`와 "삭제·모르는 카테고리는 미분류" 규칙, `TodoService.day(_:)`가 쓰는 `store.fetchAll()`.
- Produces:

  ```swift
  public struct PastTodo: Equatable, Sendable, Identifiable {
    public let todo: Todo
    public let category: Category?   // 삭제됐거나 모르는 카테고리면 nil
    public var id: UUID { todo.id }
  }
  public enum PastTodos {
    public static let windowDays = 14
    /// 날짜가 [reference-days, reference-1]이고 삭제 표시가 없는 할 일. 끝낸 것도 포함한다.
    /// 순서: 날짜 내림차순 → 카테고리 순서(미분류 맨 뒤) → 할 일 순서.
    public static func make(reference: CalendarDate, days: Int, categories: [Category], todos: [Todo]) -> [PastTodo]
  }
  extension TodoService {
    public func pastTodos(before reference: CalendarDate, days: Int = PastTodos.windowDays) async throws -> [PastTodo]
  }
  ```

- [ ] **Step 1: 실패하는 테스트를 쓴다** (`PastTodosTests`, 기준 날짜 `ref` = 2026-12-01, `days: 14`)
  - `includesBothEndsOfTheWindow`: 날짜가 ref-15, ref-14, ref-1, ref, ref+1인 할 일 다섯 → 결과의 날짜는 `[ref-1, ref-14]`.
  - `keepsDoneTodos`: ref-2의 끝낸 할 일이 결과에 있고 `todo.isDone == true`.
  - `dropsDeletedTodos`: `deletedAt != nil`이면 빠진다.
  - `treatsDeletedOrUnknownCategoryAsUncategorized`: 삭제된 카테고리 id, 목록에 없는 id → 둘 다 `category == nil`.
  - `ordersByDateDescThenCategoryThenTodo`: ref-1에 카테고리 B(sortOrder 1)의 할 일 1개, 카테고리 A(sortOrder 0)의 할 일 2개(sortOrder 1, 0), 미분류 1개, ref-3에 1개 → 제목 순서가 `[A0, A1, B, 미분류, ref-3 것]`.
  - `TodoServiceTests`에 `pastTodosReadsFromTheStore`: 서비스로 ref-1에 할 일 하나, ref에 하나 추가 → `pastTodos(before: ref)`의 제목이 ref-1 것 하나.
- [ ] **Step 2: 코어 테스트를 돌려 컴파일 실패를 확인한다.**
- [ ] **Step 3: 위 Produces의 시그니처대로 구현한다.** `DaySnapshot.make`가 정렬·미분류 판정에 쓰는 내부 함수가 있으면 그것을 같이 쓴다(없으면 `internal`로 올려 공유한다. 규칙을 두 번 적지 않는다).
- [ ] **Step 4: 코어 테스트 통과를 확인한다.**
- [ ] **Step 5: 커밋** `feat(core): 지난 14일의 할 일 조회`

### Task 2: 앱 순수 계산 — 섹션·문장, 미루기 대상

**Files:**

- Create: `app/ThinkTodo/Day/TodayBriefing.swift`, `app/ThinkTodo/Day/PostponePlan.swift`
- Modify: `app/ThinkTodo/Components/AppAction.swift`
- Test: `app/ThinkTodoTests/TodayBriefingTests.swift`, `PostponePlanTests.swift`, `ComponentGalleryTests.swift`

**Interfaces:**

- Consumes: `PastTodo`(Task 1), `DaySnapshot`(`groups`, `candidates`, `doneCount`, `totalCount`).
- Produces:
  ```swift
  struct TodayBriefing: Equatable {
    struct Row: Equatable, Identifiable {
      let todo: Todo
      let category: TodoCategory?
      let isPast: Bool
      var id: UUID { todo.id }
    }
    let overdue: [Row]        // 그릴 행(자리에 남긴 끝낸 행 포함)
    let remaining: [Row]
    let candidates: [Routine]
    let done: [Row]
    let overdueCount: Int     // 실제로 안 끝낸 지난 할 일 수
    let remainingCount: Int   // snapshot.totalCount - snapshot.doneCount
    let doneCount: Int        // snapshot.doneCount
    let totalCount: Int       // snapshot.totalCount
    var message: String { get }
    var isEmpty: Bool { get }  // 세 섹션에 그릴 행도 후보도 없다
    static func make(snapshot: DaySnapshot, past: [PastTodo], kept: Set<UUID>) -> TodayBriefing
    static func message(remaining: Int, total: Int, overdue: Int, candidates: Int) -> String
  }

  struct PostponePlan: Equatable {
    struct Quick: Equatable { let action: AppAction; let date: CalendarDate }
    let quick: [Quick]              // 첫 항목이 행 스와이프·메뉴의 "미루기" 대상
    let pickerDefault: CalendarDate
    static func make(todoDate: CalendarDate, today: CalendarDate) -> PostponePlan
  }
  ```
  `AppAction`에 `case postponeToday` — `symbolName: "arrow.uturn.down"`, `title: "오늘로"`, `accessibilityLabel: "오늘로 옮기기"`, `showsTitle: false`.
- 섹션 규칙(`kept` = 이번에 체크를 바꾼 id 묶음):
  - `overdue` = 지난 할 일 중 `!isDone || kept.contains(id)`. 순서는 `past` 그대로.
  - `remaining` = 오늘 할 일 중 `isDone == kept.contains(id)`(안 끝냈고 안 건드린 것 + 방금 끝낸 것).
  - `done` = 오늘 할 일 중 `isDone != kept.contains(id)`(끝냈고 안 건드린 것 + 방금 체크를 푼 것).
  - 오늘 할 일의 순서는 스냅샷의 그룹 순서를 펼친 것.

- [ ] **Step 1: 실패하는 테스트를 쓴다**
  - `TodayBriefingTests.messages` (인자 7쌍, 설계 4.2의 글자 그대로):

    | remaining, total, overdue, candidates | 기대                                              |
    | ------------------------------------- | ------------------------------------------------- |
    | 3, 5, 2, 0                            | `오늘 3개 남았고, 밀린 일이 2개 있어요.`          |
    | 3, 5, 0, 1                            | `오늘 3개 남았어요.`                              |
    | 0, 4, 2, 0                            | `오늘 할 일은 다 끝냈어요. 밀린 일이 2개 있어요.` |
    | 0, 4, 0, 0                            | `오늘 할 일을 다 끝냈어요.`                       |
    | 0, 0, 2, 1                            | `오늘 잡힌 일은 없고, 밀린 일이 2개 있어요.`      |
    | 0, 0, 0, 2                            | `오늘 잡힌 일은 없어요. 루틴 후보가 2개 있어요.`  |
    | 0, 0, 0, 0                            | `오늘 잡힌 일이 없어요. +로 추가해 보세요.`       |

  - `splitsIntoThreeSections`: 오늘 미완료 2·완료 1, 지난 미완료 1·지난 완료 1, 후보 1, `kept: []` → `overdue.count == 1`, `remaining.count == 2`, `done.count == 1`, `candidates.count == 1`, `overdueCount == 1`, `remainingCount == 2`(후보는 세지 않는다), `doneCount == 1`, `overdue[0].isPast == true`.
  - `keepsJustCheckedRowsInPlaceButCountsThemAsDone`: 오늘 할 일 A가 끝났고 `kept: [A]` → A는 `remaining`에 있고 `done`은 비었으며 `remainingCount == 0`, `doneCount == 1`. 지난 할 일 P가 끝났고 `kept: [P]` → P는 `overdue`에 있고 `overdueCount == 0`, `doneCount`는 변함없다.
  - `keepsJustUncheckedRowsInDone`: 오늘 할 일 B가 미완료이고 `kept: [B]` → B는 `done`에 있고 `remainingCount == 1`.
  - `emptyWhenNothingToDraw`: 빈 스냅샷, `past: []` → `isEmpty == true`. 후보만 1개여도 `isEmpty == false`.
  - `PostponePlanTests`: `today` = 12/1.
    - `pastTodoGoesToToday`: `todoDate` 11/29 → `quick == [.init(action: .postponeToday, date: 12/1), .init(action: .postponeTomorrow, date: 12/2)]`, `pickerDefault == 12/2`.
    - `todayTodoGoesToNextDay`: 12/1 → `quick == [.init(action: .postponeTomorrow, date: 12/2)]`, `pickerDefault == 12/2`.
    - `futureTodoGoesToItsNextDay`: 12/5 → `quick[0].date == 12/6`, `pickerDefault == 12/6`.
  - `ComponentGalleryTests.onlyThreeActionsShowTitle`은 그대로 통과해야 한다(`postponeToday`는 글자를 보이지 않는다). `actionFieldsAreNotEmpty`는 `allCases`라 새 case를 자동으로 덮는다.
- [ ] **Step 2: 앱 테스트를 돌려 컴파일 실패를 확인한다.**
- [ ] **Step 3: 시그니처대로 구현한다.**
- [ ] **Step 4: 앱 테스트 통과를 확인한다.**
- [ ] **Step 5: 커밋** `feat(app): 오늘 브리핑 섹션·문장과 미루기 대상 계산`

### Task 3: `DayViewModel`·`AppScreens` 넓히기

**Files:**

- Modify: `app/ThinkTodo/Day/DayViewModel.swift`, `app/ThinkTodo/Views/AppScreens.swift`
- Test: `app/ThinkTodoTests/DayViewModelTests.swift`, `AppScreensTests.swift`

**Interfaces:**

- Consumes: `TodoService.pastTodos(before:days:)`, `TodayBriefing.make`.
- Produces (`DayViewModel`):

  ```swift
  init(service: TodoService, date: CalendarDate = .today(), includesPast: Bool = false,
       onLocalChange: @escaping @MainActor () -> Void = {})
  private(set) var past: [PastTodo]          // includesPast가 꺼져 있으면 늘 빈 배열
  private(set) var kept: Set<UUID>           // 자리에 남길 id. 저장하지 않는다
  var briefing: TodayBriefing { get }        // TodayBriefing.make(snapshot:past:kept:)
  func settle()                              // kept를 비운다
  ```
  - `load()`는 `includesPast`이면 `service.day(date)`와 같은 세대(`loadGeneration`) 안에서 `service.pastTodos(before: date)`를 함께 읽어 한 번에 반영한다.
  - `todo(id:)`는 스냅샷에서 못 찾으면 `past`에서 찾는다(끝낸 지난 할 일도).
  - `toggle(_:)`는 `includesPast`이고 쓰기가 성공했을 때 `kept`에서 그 id를 뒤집는다(있으면 빼고 없으면 넣는다). 실패하면 그대로 둔다.
  - `select(_:)`로 날짜가 바뀌면 `kept`를 비운다.
  - `AppScreens`: `today`만 `includesPast: true`로 만든다. `picked`는 기본값.

- [ ] **Step 1: 실패하는 테스트를 쓴다** (`DayViewModelTests`, `makeModel`에 `includesPast` 인자를 더한다. 오늘 = 모델의 `date`)
  - `todayModelLoadsPastTodos`: 어제 할 일 1개, 오늘 1개 → `load()` 뒤 `past.count == 1`, `briefing.overdueCount == 1`, `snapshot.totalCount == 1`.
  - `modelWithoutPastLoadsNone`: 같은 데이터, `includesPast: false` → `past.isEmpty`.
  - `todoByIdFindsPastTodos`: 어제 할 일의 id로 `todo(id:) != nil`.
  - `togglingAPastTodoKeepsItInPlace`: 어제 할 일을 `toggle` → `todo(id:)?.isDone == true`, `briefing.overdue.map(\.id) == [id]`, `briefing.overdueCount == 0`, `snapshot.doneCount`·`totalCount`는 그대로. 이어서 `settle()` → `briefing.overdue.isEmpty`.
  - `togglingTwiceLeavesTheRowWhereItWas`: 오늘 할 일을 두 번 `toggle` → `kept.isEmpty`, `briefing.remaining.map(\.id) == [id]`, `briefing.done.isEmpty`.
  - `togglingATodayTodoKeepsItInRemainingUntilSettled`: 한 번 `toggle` → `remaining`에 있고 `doneCount == 1`. `settle()` 뒤 `done`에 있다.
  - `postponingAPastTodoToTodayMovesItToRemaining`: 어제 할 일을 `postpone(id, to: date)` → `past.isEmpty`, `briefing.remaining.map(\.id) == [id]`.
  - `selectingANewDayClearsKeptAndMakesYesterdayOverdue`: 오늘 할 일(미완료) A, 다른 할 일 B를 `toggle`한 뒤 `select(date.adding(days: 1))` → `kept.isEmpty`, `briefing.overdue`에 A가 있고 B는 없다.
  - `AppScreensTests.onlyTodayModelLoadsPast`: 어제 할 일 1개를 넣고 `reloadAll()` → `screens.today.past.count == 1`, `screens.picked.past.isEmpty`.
- [ ] **Step 2: 앱 테스트를 돌려 실패를 확인한다.**
- [ ] **Step 3: 위 Interfaces대로 구현한다.** 지난 할 일 읽기를 스냅샷 반영 뒤에 따로 하지 않는다(같은 세대 가드 안에서 둘을 읽은 뒤 한 번에 넣는다).
- [ ] **Step 4: 앱 테스트 통과를 확인한다.**
- [ ] **Step 5: 커밋** `feat(app): 오늘 모델이 지난 할 일과 자리에 남길 행을 든다`

### Task 4: 새 컴포넌트 3개와 갤러리

**Files:**

- Create: `app/ThinkTodo/Components/BriefingMessageCard.swift`, `StatusSectionHeader.swift`, `BriefingRow.swift`
- Modify: `app/ThinkTodo/Components/ComponentGallery.swift`
- Test: `app/ThinkTodoTests/ComponentGalleryTests.swift`, `BriefingRowTests.swift`

**Interfaces:**

- Consumes: `SurfaceCard`, `ListRowFrame`, `CheckToggle`, `MemoIndicator`, `TodoRow`의 완료 모양(취소선·글자색)을 그대로 따른다.
- Produces:
  ```swift
  struct BriefingMessageCard: View { init(_ message: String) }
  struct StatusSectionHeader: View {
    /// isExpanded가 nil이면 접히지 않는 머리글. 값이 있으면 버튼이고 화살표를 그린다.
    init(_ title: String, count: Int, isExpanded: Bool? = nil, onToggle: @escaping () -> Void = {})
  }
  struct BriefingRow: View {
    init(title: String, isDone: Bool, hasMemo: Bool, colorHex: String?, detail: BriefingRowDetail,
         isSelected: Bool = false, onToggle: @escaping () -> Void)
  }
  struct BriefingRowDetail: Equatable {
    let date: CalendarDate?        // 밀린 일만
    let categoryName: String?
    var text: String { get }                 // "11/29 · Dev", "11/29", "Dev", ""
    var accessibilityText: String { get }    // "11월 29일, Dev", "11월 29일", "Dev", ""
  }
  ```
  `GallerySection`에 `case briefing`(제목 `"오늘 브리핑"`)을 `rowsMore` 뒤에 넣는다.
- 모양 규칙: 메시지 카드는 `SurfaceCard` 안 한 문장(`Typography.body`, `textPrimary`). 행은 왼쪽 체크, 제목 한 줄 말줄임, 메모 표시, 오른쪽 끝 보조 글자(`Typography.label`, `textSecondary`, 카테고리 이름 앞 색 점). 큰 글자 크기(`dynamicTypeSize.isAccessibilitySize`)에서는 보조 글자를 제목 아래 줄로 내린다. 색 점은 접근성에서 숨긴다. 접히는 머리글은 `.isButton`이고 접근성 값으로 "펼침"/"접힘"을 알린다.

- [ ] **Step 1: 실패하는 테스트를 쓴다**
  - `BriefingRowTests.detailText`: (11/29, "Dev") → `"11/29 · Dev"` / `"11월 29일, Dev"`; (11/29, nil) → `"11/29"` / `"11월 29일"`; (nil, "Dev") → `"Dev"` / `"Dev"`; (nil, nil) → `""` / `""`.
  - `ComponentGalleryTests`: 기존의 "실행 인자로 섹션 찾기" 테스트에 `briefing`을 더하고, `GallerySection.briefing.title == "오늘 브리핑"`.
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: 컴포넌트와 갤러리 섹션(`private struct BriefingSection: View`)을 만든다.** 갤러리에는 메시지 카드 1개, 머리글 2종(고정, 접힘·펼침), 행 4종(오늘 미완료, 밀린 일 + 메모, 완료, 미분류 밀린 일)을 놓는다.
- [ ] **Step 4: 앱 테스트 통과를 확인한다.**
- [ ] **Step 5: 커밋** `feat(app): 브리핑 메시지 카드·상태 머리글·브리핑 행`

### Task 5: 오늘 탭 목록 교체와 `+`, iOS 연결

오늘 탭에서 `AddTodoField`가 사라지므로 맥의 요청 값 끄기도 **이 Task에서** 옮긴다(나누면 사이 커밋에서 맥 딥링크가 한 번만 동작한다). 맥에서 여는 화면 자체는 Task 8에서 만든다. 이 Task가 끝난 시점의 맥은 "요청을 받으면 오늘로 옮기고 요청 값을 끈다"까지다.

**Files:**

- Create: `app/ThinkTodo/Day/TodayBriefingList.swift`
- Modify: `app/ThinkTodo/Views/TodayScreen.swift`, `PhoneRoot.swift`, `MacRoot.swift`, `app/ThinkTodo/Day/DayListView.swift`(`PinnedSectionHeader`를 파일 밖에서 쓸 수 있게 하거나 새 머리글이 같은 고정 바탕을 갖게 한다)
- Test: `app/ThinkTodoTests/AddRequestTests.swift`

**Interfaces:**

- Consumes: `DayViewModel.briefing`, `settle()`, `PostponePlan.make`, Task 4의 컴포넌트, `CandidateRow(routine:onAccept:onSkip:)`, `TodaySummarySlot`, 환경값 `defersErrorAlert`.
- Produces:
  ```swift
  struct TodayBriefingList: View {
    init(model: DayViewModel, today: CalendarDate, selection: Binding<UUID?>? = nil)
  }
  // TodayScreen: 두 init에 `isAddPresented: Binding<Bool>`를 더한다.
  //   init(screens: AppScreens, isAddPresented: Binding<Bool>)
  //   init(screens: AppScreens, selection: Binding<UUID?>, isAddPresented: Binding<Bool>)
  /// 요청 값을 받아 끄고, 열어야 하면 true를 돌려준다. 두 루트가 함께 쓴다.
  enum AddRequest {
    static func consume(_ request: Binding<Bool>) -> Bool
  }
  ```
- 목록 규칙:
  - 맨 위 `BriefingMessageCard(briefing.message)`, 그다음 섹션 "밀린 일"(`overdueCount`), "오늘 남은 일"(`remainingCount`, 행 아래에 후보 행), "끝낸 일"(`doneCount`, 기본 접힘, `@State`로만 든다), 맨 아래 `TodaySummarySlot()`. 그릴 행이 없는 섹션은 머리글도 그리지 않는다. `briefing.isEmpty`면 카드만.
  - 행 누르기: `DayListView.row()`와 같은 방식(선택 바인딩이 없으면 `NavigationLink(value: todo.id)`, 있으면 선택).
  - 스와이프·컨텍스트 메뉴: `DayListView`의 193~217행과 같은 구성. 미루기 대상은 `PostponePlan.make(todoDate: todo.date, today: today).quick[0]`(아이콘과 날짜 모두). 삭제는 그대로.
  - 오류 알림: `DayListView`의 153~161행과 같은 알림을 단다(`defersErrorAlert`가 켜져 있으면 미룬다).
  - 정리: `.onDisappear { model.settle() }`와 `scenePhase`가 `.active`로 바뀔 때 `model.settle()`.
  - 순서 바꾸기("편집")와 입력 줄은 없다.
- `TodayScreen`: 머리의 `완료/전체`는 그대로 `snapshot.doneCount/totalCount`. 그 오른쪽에 `IconButton(.add) { isAddPresented.wrappedValue = true }`를, `accessibilityElement(children: .combine)` 묶음 **밖**에 둔다. `listFocusRequest`와 `requestingAddFocus`는 지운다.
- `PhoneRoot`: `TodayScreen(screens:isAddPresented:)`에 시트를 여는 바인딩을 넘긴다(`+`를 누르면 `memoFocusToken += 1; showsQuickMemo = true`). 요청 처리의 "받자마자 끈다"는 `AddRequest.consume`으로 바꾼다. 닫힘 규칙은 Task 7에서 넣는다.
- `MacRoot`: `@State private var showsQuickMemo = false`를 두고 `TodayScreen`에 넘긴다. 요청 처리: `if AddRequest.consume(addFocusRequest) { show(.today); showsQuickMemo = true }`.

- [ ] **Step 1: 실패하는 테스트를 쓴다** (`AddRequestTests`)
  - `consumeTurnsTheRequestOff`: 값 `true`인 바인딩 → `consume`이 `true`를 돌려주고 값은 `false`.
  - `consumeIgnoresAnIdleRequest`: 값 `false` → `false`, 값 그대로.
  - `secondRequestIsSeenAgain`: `true` → consume → 다시 `true`로 → consume이 또 `true`.
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: `AddRequest`, `TodayBriefingList`를 만들고 `TodayScreen`, `PhoneRoot`, `MacRoot`를 고친다.**
- [ ] **Step 4: 앱 테스트(맥) 통과와 iOS 빌드 성공을 확인한다.**
- [ ] **Step 5: iOS 시뮬레이터에서 `-ThinkTodoIsolated -seedDemo`로 띄워 확인한다**: 세 섹션과 문장이 보인다, 체크한 행이 자리에 남고 숫자는 바로 바뀐다, 탭을 옮겼다 오면 정리된다, `+`가 빠른 메모를 연다, 달력 탭의 입력 줄과 "편집"은 그대로다.
- [ ] **Step 6: 커밋** `feat(app): 오늘 탭을 브리핑 목록으로 바꾸고 + 버튼을 단다`

### Task 6: 지난 날짜 할 일의 미루기 (상세)

**Files:**

- Modify: `app/ThinkTodo/Day/PostponeMenu.swift`, `app/ThinkTodo/Day/TodoDetailView.swift`(70행 근처)
- Test: Task 2의 `PostponePlanTests`가 규칙을 덮는다. 여기서는 `DayViewModelTests`에 한 개를 더한다.

**Interfaces:**

- Consumes: `PostponePlan.make(todoDate:today:)`.
- Produces: `PostponeMenu(date: CalendarDate, today: CalendarDate, onPostpone: @escaping (CalendarDate) -> Void)`.
  - `plan.quick`의 항목마다 `IconButton(item.action) { onPostpone(item.date) }`를 순서대로 그린다(지난 날짜면 "오늘로", "내일로" 두 개).
  - 글자 버튼 "미루기"(날짜 고르기)의 기본 날짜는 `plan.pickerDefault`.
  - `TodoDetailView`는 `today: CalendarDate.today()`를 넘긴다(달력에서 연 상세도 같은 코드라 설계 4.6의 "달력의 상세에도 적용"이 따라온다).

- [ ] **Step 1: 동작을 고정하는 테스트를 쓴다(지금도 통과한다. 상세가 닫히는 근거를 묶어 두는 것이다)** — `DayViewModelTests.detailPostponeOfAPastTodoToTodayClosesTheDetailSource`: 달력 쪽 모델(`includesPast: false`, 날짜 = 어제)에서 어제 할 일을 `postpone(id, to: 오늘)` → 그 모델의 `todo(id:) == nil`(상세가 닫히는 근거).
- [ ] **Step 2~3: `PostponeMenu`와 호출부를 고친다(시그니처가 바뀌어 호출부가 컴파일되지 않는 것이 이 Task의 실패 신호다).** 갤러리에 `PostponeMenu`가 있으면 지난 날짜 예시를 하나 더한다.
- [ ] **Step 4: 앱 테스트 통과를 확인한다.**
- [ ] **Step 5: 커밋** `feat(app): 지난 날짜 할 일은 오늘 기준으로 미룬다`

### Task 7: 빠른 메모 — 닫힘 규칙과 공용 본문 (iOS)

**Files:**

- Create: `app/ThinkTodo/Day/QuickMemoPresentation.swift`, `app/ThinkTodo/Day/QuickMemoForm.swift`
- Modify: `app/ThinkTodo/Day/QuickMemoSheet.swift`, `app/ThinkTodo/Views/PhoneRoot.swift`
- Test: `app/ThinkTodoTests/QuickMemoPresentationTests.swift`, `QuickMemoDraftTests.swift`

**Interfaces:**

- Produces:
  ```swift
  enum QuickMemoCloseRule: Equatable { case staysOpen, closesAfterAdd }
  enum QuickMemoOpener: Equatable { case addButton, deepLink }
  enum QuickMemoPresentation {
    /// current: 지금 열려 있으면 그 규칙, 닫혀 있으면 nil. alwaysStaysOpen: 맥이면 true.
    static func rule(opener: QuickMemoOpener, current: QuickMemoCloseRule?, alwaysStaysOpen: Bool) -> QuickMemoCloseRule
  }
  /// 제목 "빠른 메모", 입력 캡슐, 카테고리 칩 줄, 안내 한 줄, 저장 실패 표시. iOS 시트와 맥이 함께 쓴다(#if 밖).
  struct QuickMemoForm: View {
    init(model: DayViewModel, focusToken: Int, closeRule: QuickMemoCloseRule, onClose: @escaping () -> Void)
  }
  // QuickMemoSheet(model:focusToken:closeRule:) — iOS 전용 껍데기(높이 맞춤, 끌어 닫기 막기, "완료").
  ```
- 규칙: `alwaysStaysOpen`이면 `.staysOpen`. 아니고 `current`가 있으면 `current` 그대로. 아니면 `addButton → .staysOpen`, `deepLink → .closesAfterAdd`.
- `.staysOpen`에서 저장에 성공하면: 입력을 비우고(`QuickMemoDraft.textAfterSuccessfulSave` 그대로), 고른 카테고리와 포커스를 유지하고, 닫지 않는다. `.closesAfterAdd`는 지금 동작(성공하고 글이 비면 닫는다).
- 글 보호(끌어 닫기 막기, "완료" 때 저장, 실패 시 글 유지와 `saveError` 표시, `saveDraftOnDisappear`)는 두 규칙 모두 지금 그대로다.
- `PhoneRoot`: `@State private var memoCloseRule: QuickMemoCloseRule?`(닫히면 nil). `+`는 `opener: .addButton`, 요청 값은 `.deepLink`로 `rule(...)`을 불러 넣는다. 시트가 사라질 때 nil로 돌린다.

- [ ] **Step 1: 실패하는 테스트를 쓴다** (`QuickMemoPresentationTests`)
  - `addButtonStaysOpen`: `(.addButton, nil, false) == .staysOpen`.
  - `deepLinkClosesAfterAdd`: `(.deepLink, nil, false) == .closesAfterAdd`.
  - `deepLinkWhileOpenKeepsTheCurrentRule`: `(.deepLink, .staysOpen, false) == .staysOpen`, `(.addButton, .closesAfterAdd, false) == .closesAfterAdd`.
  - `macAlwaysStaysOpen`: `(.deepLink, nil, true) == .staysOpen`, `(.deepLink, .closesAfterAdd, true) == .staysOpen`.
  - `QuickMemoDraftTests`의 기존 글 보호 테스트는 고치지 않고 통과해야 한다.
- [ ] **Step 2: 실패를 확인한다.**
- [ ] **Step 3: 본문을 `QuickMemoForm`으로 옮기고 `QuickMemoSheet`를 껍데기로 줄인 뒤 `PhoneRoot`를 잇는다.**
- [ ] **Step 4: 앱 테스트(맥)와 iOS 빌드를 확인한다.**
- [ ] **Step 5: 시뮬레이터 확인**: `+`로 열어 두 개를 이어 적고 "완료"로 닫는다. `xcrun simctl openurl <기기> thinktodo://add`로 열면 하나 적고 닫힌다. `+`로 연 채 딥링크를 보내면 닫히지 않고 이어 적기가 유지된다.
- [ ] **Step 6: 커밋** `feat(app): 빠른 메모가 + 로 열면 이어 적는다`

### Task 8: 맥 — 빠른 메모 열기, 요청 값, ⌘N

**Files:**

- Modify: `app/ThinkTodo/Views/MacRoot.swift`, `TodayScreen.swift`, `RootView.swift`, `app/ThinkTodo/ThinkTodoApp.swift`, `AppDeepLink.swift`(주석)
- Test: `app/ThinkTodoTests/AddRequestTests.swift`

**Interfaces:**

- Consumes: `QuickMemoForm`(Task 7, `closeRule: .staysOpen`), `AddRequest.consume`(Task 5), `MacRoot.showsQuickMemo`(Task 5).
- Produces:
  - `RootView(environment:scheduler:addRequest: Binding<Bool>)` — `@State addFocusPending`을 없애고 받은 바인딩을 환경값 `addFocusRequest`로 내린다. `onOpenURL`은 그 바인딩을 켠다.
  - `ThinkTodoApp`: `@State private var addRequested = false`를 들고 `RootView`에 넘긴다. 맥 장면에 `.commands { CommandGroup(replacing: .newItem) { Button("새 할 일") { addRequested = true }.keyboardShortcut("n") } }`.
  - `MacRoot`: 빠른 메모가 화면에 떠 있는 동안 `.environment(\.defersErrorAlert, true)`(iOS의 `memoOnScreen`과 같은 방식).

- [ ] **Step 1: 팝오버가 글 보호를 지키는지 먼저 확인한다.** `TodayScreen`의 `+`에 `.popover(isPresented:)`로 `QuickMemoForm`을 붙여 빌드하고, 코드로 판단한다: 바깥 클릭으로 닫힐 때 (a) 적던 글이 `saveDraftOnDisappear`로 저장되는가, (b) 저장이 실패하면 글을 남긴 채 열어 둘 수 있는가. 맥 앱을 직접 띄우지 않으므로 (b)를 코드와 문서(`interactiveDismissDisabled`가 맥 팝오버에 듣는지)로 확정할 수 없으면 **시트로 간다**.
  - 팝오버로 지켜진다 → 팝오버(폭은 구현자 재량, 320~380).
  - 지켜지지 않거나 확정할 수 없다 → `.sheet`로 열고 닫기 버튼(`AppAction.close`)과 esc를 단다. 결과와 근거를 보고에 적는다.
- [ ] **Step 2: 실패하는 테스트를 쓴다** — `AddRequestTests.commandAndDeepLinkShareOneRequest`: 같은 바인딩을 두 번 켜고 그때마다 `consume` → 두 번 다 `true`(두 번째 ⌘N·딥링크도 열린다).
- [ ] **Step 3: `RootView`·`ThinkTodoApp`·`MacRoot`를 고친다.** 주석을 함께 고친다: `RootView.swift`(요청을 끄는 곳), `AppDeepLink.swift`(`addFocusRequest`의 뜻: "입력창 포커스"가 아니라 "빠른 메모 열기"), `MacRoot.swift`, `TodayScreen.swift`, `QuickMemoSheet.swift`.
- [ ] **Step 4: 앱 테스트(맥) 통과와 iOS 빌드를 확인한다.** 메뉴에 "새 창" 항목이 남지 않는지는 `CommandGroup(replacing: .newItem)`으로 갈음하고, 실제 메뉴 확인은 "사용자 확인 필요"로 보고한다.
- [ ] **Step 5: 커밋** `feat(app): 맥에서 +·딥링크·⌘N이 빠른 메모를 연다`

### Task 9: 데모 데이터, 화면 캡처, 마무리

**Files:**

- Modify: `app/ThinkTodo/DemoSeed.swift`
- Test: `app/ThinkTodoTests/DemoSeedTests.swift`
- Create: `design-gallery/applied/`의 캡처 파일

**Interfaces:**

- Produces: `DemoSeed.overdueDays(before today: CalendarDate) -> [CalendarDate]` = `[today-1, today-3]`. `seed`는 이 날짜들에 안 끝낸 할 일을 하나씩(하나는 메모 있음, 하나는 미분류) 넣는다. `otherDays(inMonthOf:)`와 그 테스트는 고치지 않는다.
- 주의: `otherDays`가 같은 날짜를 이미 쓰고 있을 수 있다. 지난 날짜에 더 넣는 것은 괜찮지만, `seedSpreadsTodosOverOtherDaysOfThisAndNextMonth`와 `otherDaysStayInTheMonthAndSkipToday`가 "그달 날짜만"을 전제로 하면 깨진다(1일이면 `today-1`이 전달이다). 깨지면 그 테스트의 단언을 "`otherDays`와 `nextMonthDays`와 `overdueDays`의 합집합"으로 넓힌다.

- [ ] **Step 1: 실패하는 테스트를 쓴다** — `seedAddsOverdueTodos`: `today` = 12/1로 `seed` → `service.pastTodos(before: today)` 중 안 끝낸 것이 2개 이상이고 날짜에 11/30과 11/28이 있다. `overdueDaysAreBeforeToday`(인자 `todays`): 모든 날짜가 `today`보다 앞이고 `today-14` 이상.
- [ ] **Step 2~4: 실패 확인, 구현, 코어·앱(맥) 테스트 전체와 iOS 빌드 통과.** 테스트 수를 보고에 적는다.
- [ ] **Step 5: 시뮬레이터 캡처**(`-ThinkTodoIsolated -seedDemo`, `-gallery briefing`)를 `design-gallery/applied/`에 둔다: 오늘(세 섹션), 체크 직후, 끝낸 일 펼침, 빈 상태, 빠른 메모(이어 적기), 밀린 일 상세의 미루기, 갤러리 섹션. 큰 글자 크기 한 장. Review Focus 5번(밀린 일 상세에서 편집·삭제·"오늘로")을 손으로 확인한다.
- [ ] **Step 6: 커밋** `feat(app): 데모 데이터에 밀린 일을 넣고 브리핑 화면을 캡처한다`
- [ ] **Step 7: 보고** — 바뀐 파일, 테스트 결과(코어·앱 개수), 판단한 것(특히 Task 8 Step 1의 갈래), 확인하지 못한 것(맥 화면, ⌘N 메뉴)을 적어 총괄 세션에 보낸다. 병합·push는 하지 않는다.
