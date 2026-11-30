# 화면 구조 개편 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 앱을 오늘 / 달력 / 관리 / 설정 섹션으로 나누고, 달력 날짜에 카테고리 색이 섞이며 차오르는 진행 링을 그리고, 맥은 같은 구조를 사이드바와 오른쪽 상세 칸으로 펼친다.

**Architecture:** 코어에 날짜별 진행(전체 수 + 카테고리별 완료 수) 조회를 하나 추가한다. 앱은 뷰모델을 `AppScreens` 한 곳에서 조립하고(하루 뷰모델 둘: 오늘, 달력의 고른 날), 어느 쪽에서 쓰든 `AppScreens`가 전부 다시 읽힌다. 하루 목록은 `DayListView` 하나를 오늘·달력·맥이 같이 쓴다. iOS 루트는 `TabView`, macOS 루트는 `NavigationSplitView` + `.inspector`.

**Tech Stack:** Swift 6 / SwiftUI / Swift Testing, XcodeGen(`app/project.yml`), 로컬 패키지 `app/Packages/ThinkTodoCore`. 서버·동기화 계약은 건드리지 않는다.

**Spec:** `docs/superpowers/specs/2026-11-30-screen-structure-design.md` (실행자는 이 문서도 읽는다)

## Global Constraints

- 배포 타깃 iOS 17.0 / macOS 14.0. 새 의존성 없음. 서버(`server/`)와 `docs/sync-contract.md`는 바꾸지 않는다.
- 사라지면 안 되는 동작: 완료, 내일로, 삭제, 순서 바꾸기, 루틴 후보, 고친 칸만 저장, 로그인 요청 시트, 맥 단일 창(`Window("ThinkTodo", id: "main")`).
- 루틴 후보와 삭제된 할 일은 진행 집계에 넣지 않는다.
- 색은 저장된 `#RRGGBB`를 그대로 그린다. 바탕 `#191919`, 포인트 `#F2C94C`, 항상 다크. 색·글꼴·여백 다듬기는 하지 않는다(impeccable 단계).
- 달력은 일요일 시작. 요약 자리는 화면에 아무것도 그리지 않는다("준비 중" 카드 금지).
- macOS 앱을 직접 띄워 조작하지 않는다(ledger Ruling). 맥은 빌드·테스트까지만 하고 화면 확인은 사용자 목록으로 남긴다.
- 이 작업은 묶음 3(S4·A5·A6)과 동시에 진행된다. 별도 worktree·브랜치에서 하고, 그 브랜치에만 커밋한다(작업마다 한 번, `.xcodeproj` 제외). `main`으로 합치는 것은 사용자가 말할 때만 한다.
- 묶음 3 소유라 고치지 않는 파일: `app/project.yml`, `ThinkTodo/ThinkTodoApp.swift`, `ThinkTodo/AppEnvironment.swift`, `ThinkTodo/Settings/*`, `ThinkTodo/Manage/*`, `server/`, 위젯·알림 파일. 고쳐야 할 이유가 생기면 멈추고 보고한다.
- `thoughts.md`, `ai-workflow.md`, ledger는 Task 6 전까지 건드리지 않는다(두 쪽이 끝에 덧붙여 충돌한다).
- iOS 시뮬레이터는 브리프가 정한 기기만 쓴다(묶음 3과 같은 기기에 같은 앱을 설치하면 서로 덮어쓴다).
- 파일을 만들거나 지운 작업은 빌드 전에 `xcodegen generate`.
- 명령(출력은 `| tail -30`):
  - 코어: `cd app/Packages/ThinkTodoCore && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test 2>&1 | tail -30`
  - 앱 테스트: `cd app && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -scheme ThinkTodo -destination 'platform=macOS' 2>&1 | tail -30`
  - iOS 빌드: `cd app && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -scheme ThinkTodo -destination 'generic/platform=iOS Simulator' build 2>&1 | tail -30`

## Review Focus

1. 맥 상세 칸에서 다른 할 일을 고르면, 앞 할 일에 입력하던 제목·메모가 새 할 일에 저장되면 안 된다 → Task 5 (`.id`, 수동 확인 1번).
2. 옮겨 온 카테고리의 팔레트 밖 색, 소문자 hex, 깨진 색 글자 → 제 색 / 회색. Task 2 테스트.
3. 자정을 넘기거나 며칠 뒤 앱을 다시 열면 오늘 탭은 새 오늘로 가고, 달력의 고른 날은 그대로다 → Task 3 테스트.
4. 오늘과 달력의 고른 날이 같은 날일 때 한쪽에서 완료·미루기·삭제하면 다른 쪽 목록과 링이 같이 바뀐다. 카테고리 색을 바꿔도 링 색이 바뀐다 → Task 3 테스트.
5. 상세를 열어 둔 사이 그 할 일이 지워지거나 다른 날로 옮겨지면(이 기기, 동기화) 맥 상세 칸은 닫히고 저장 오류 알림은 뜨지 않는다 → Task 3 테스트(`savingAVanishedTodoRaisesNoError`) + Task 5 (수동 확인 2번).

## 파일 구조

| 파일                                                                                       | 역할                                                     |
| ------------------------------------------------------------------------------------------ | -------------------------------------------------------- |
| `ThinkTodoCore/Day/DayProgress.swift` (신규)                                               | 하루 진행 값 타입                                        |
| `ThinkTodo/Calendar/RingGradient.swift` (신규)                                             | 진행 → 링 채움 비율·색 정지점(순수 계산)                 |
| `ThinkTodo/Calendar/ProgressRing.swift` (신규)                                             | 링 그리기                                                |
| `ThinkTodo/Views/AppScreens.swift` (신규)                                                  | 뷰모델 조립, 서로 다시 읽기, 오늘 날짜 맞추기            |
| `ThinkTodo/Day/DayListView.swift` (신규)                                                   | 하루 목록(오늘·달력·맥 공용). `Day/DayView.swift`는 삭제 |
| `ThinkTodo/Views/{TodayScreen,CalendarScreen,ManageScreen,PhoneRoot,MacRoot}.swift` (신규) | 섹션 화면과 플랫폼 루트                                  |

경로 앞의 `ThinkTodoCore/`는 `app/Packages/ThinkTodoCore/Sources/ThinkTodoCore/`, `ThinkTodo/`는 `app/ThinkTodo/`.

---

### Task 1: 코어 — 날짜별 진행 조회

**Files:** Create `ThinkTodoCore/Day/DayProgress.swift` · Modify `ThinkTodoCore/Usecases/TodoService.swift:363-374` · Test `app/Packages/ThinkTodoCore/Tests/ThinkTodoCoreTests/TodoServiceTests.swift:1300`

**Interfaces (Produces):**

```swift
public struct DayProgress: Equatable, Sendable {
  public struct Segment: Equatable, Sendable {
    public let colorHex: String?   // nil = 미분류 또는 삭제된 카테고리
    public let done: Int           // 항상 1 이상
  }
  public let total: Int            // 그날 할 일 수(삭제·후보 제외), 항상 1 이상
  public let segments: [Segment]   // 완료가 있는 카테고리만. 카테고리 순서(`categories()`와 같은 정렬), nil은 맨 뒤 하나
  public var done: Int { get }     // segments의 done 합
}
// TodoService
public func monthProgress(year: Int, month: Int) async throws -> [CalendarDate: DayProgress]
```

`monthSummary`는 이 작업에서는 남기고 Task 3에서 지운다(쓰는 곳은 `MonthViewModel`과 테스트 하나뿐이고 위젯 계획 A5는 쓰지 않는다). 색이 같은 두 카테고리는 합치지 않고 세그먼트 둘로 둔다.

- [ ] **Step 1:** `monthSummaryExcludesCandidatesAndDeleted` 옆에 같은 준비물의 `monthProgressExcludesCandidatesAndDeleted`(`.done`/`.total`로 단언)를 더하고 아래 테스트도 더한다.
  - `monthProgressOrdersSegmentsByCategoryOrder`: 카테고리 A(`#56CCF2`, sortOrder 1)·B(`#EB5757`, sortOrder 0), 12월 3일에 A 완료 2·B 완료 1·B 미완료 1·미분류 완료 1 → `total == 5`, `segments == [(#EB5757,1), (#56CCF2,2), (nil,1)]`, `done == 4`.
  - `monthProgressTreatsDeletedCategoryAsUncategorized`: 완료한 할 일의 카테고리를 삭제 → 그 세그먼트의 `colorHex == nil`. 미분류 완료가 같이 있으면 nil 세그먼트는 하나로 합쳐진다.
  - `monthProgressWithNothingDoneHasNoSegments`: 할 일 2개 모두 미완료 → `total == 2`, `segments.isEmpty`, `done == 0`.
  - 할 일이 없는 날은 사전에 없다. 다른 달은 `isEmpty`.
- [ ] **Step 2:** 코어 테스트 실행 → 컴파일 실패 확인.
- [ ] **Step 3:** `DayProgress`와 `monthProgress` 구현.
- [ ] **Step 4:** 코어 테스트 통과, 앱 테스트 통과(앱은 아직 `monthSummary`를 쓴다).
- [ ] **Step 5:** 커밋.

### Task 2: 색과 링

**Files:** Modify `ThinkTodo/DesignTokens.swift` · Create `ThinkTodo/Calendar/RingGradient.swift`, `ThinkTodo/Calendar/ProgressRing.swift` · Test `app/ThinkTodoTests/DesignTokensTests.swift`, `app/ThinkTodoTests/RingGradientTests.swift` (신규)

**Interfaces:** Consumes `DayProgress`. Produces:

```swift
// DesignTokens
static let uncategorized: Color                      // 회색 #8E8E93
static let ringTrack: Color                          // 흰색 12%
static func rgb(fromHex hex: String) -> UInt32?      // "#RRGGBB"만(대소문자 무관). 그 밖은 nil
static func categoryColor(forHex hex: String?) -> Color  // nil·파싱 실패 → uncategorized. 팔레트에 없어도 그 색

struct RingGradient: Equatable {
  struct Stop: Equatable { let colorHex: String?; let location: Double }
  let fraction: Double      // done / total
  let stops: [Stop]
  init(_ progress: DayProgress)
}
struct ProgressRing: View { init(progress: DayProgress, lineWidth: CGFloat = 3) }
```

정지점 규칙: 완료 수에 비례해 `0...fraction`을 세그먼트로 나눈다. 정지점은 `첫 색 @ 0` + `각 세그먼트 색 @ 그 구간의 가운데` + `끝 색 @ fraction`. 다 한 날(`fraction == 1`)은 마지막 정지점을 `첫 색 @ 1`로 바꾼다(이음매 없음). 완료가 없으면 `stops`는 비고 `fraction == 0`.

- [ ] **Step 1:** 테스트 작성.
  - `DesignTokensTests`: `rgb(fromHex: "#56CCF2") == 0x56CCF2`, `"#1a2b3c"` → `0x1A2B3C`(팔레트 밖·소문자), `"56CCF2"`·`"#FFF"`·`"#GGGGGG"`·`""`·`"#AABBCCDD"` → nil.
  - `RingGradientTests`: (A 1, B 1, total 4) → `fraction == 0.5`, stops `[(A,0), (A,0.125), (B,0.375), (B,0.5)]` · (A 2, B 2, total 4) → `fraction == 1`, stops `[(A,0), (A,0.25), (B,0.75), (A,1)]` · (A 3, total 3) → `[(A,0), (A,0.5), (A,1)]` · (nil 1, total 2) → `[(nil,0), (nil,0.25), (nil,0.5)]` · 세그먼트 없음, total 2 → `fraction == 0`, `stops.isEmpty`.
- [ ] **Step 2:** 실패 확인 → **Step 3:** 구현. `ProgressRing`은 `ringTrack` 원 위에 `trim(from: 0, to: fraction)` + `AngularGradient`를 12시에서 시계 방향으로 그린다. 선 끝 모양과 굵기는 구현자가 정한다. 팔레트 정의(`categoryPalette`)는 그대로 둔다.
- [ ] **Step 4:** 앱 테스트 통과 → 커밋.

### Task 3: 뷰모델 조립 (`AppScreens`)

**Files:** Create `ThinkTodo/Views/AppScreens.swift` · Modify `ThinkTodo/Calendar/MonthViewModel.swift`, `ThinkTodo/Sync/SyncScheduler.swift:222-228`, `ThinkTodo/Views/RootView.swift`, `ThinkTodo/Calendar/MonthView.swift`(컴파일 유지용 최소 수정), `ThinkTodo/Day/DayView.swift`(같음) · Test `app/ThinkTodoTests/AppScreensTests.swift`(신규), `app/ThinkTodoTests/MonthViewModelTests.swift`

**Interfaces:** Consumes `monthProgress`. Produces:

```swift
// MonthViewModel: summary → progress
private(set) var progress: [CalendarDate: DayProgress]
func progress(on date: CalendarDate) -> DayProgress?   // counts(on:)은 지운다

@MainActor @Observable final class AppScreens {
  let today: DayViewModel      // 오늘 탭. 날짜는 항상 todayDate
  let picked: DayViewModel     // 달력에서 고른 날. 처음엔 오늘
  let month: MonthViewModel
  let manage: ManageViewModel
  let settings: SettingsViewModel
  private(set) var todayDate: CalendarDate
  private(set) var pendingReload: Task<Void, Never>?   // 테스트가 기다릴 수 있게

  init(environment: AppEnvironment, scheduler: SyncScheduler,
       now: @escaping @MainActor () -> CalendarDate = { .today() })
  func reloadAll() async                 // today, picked, month, manage를 다시 읽는다
  func refreshForToday() async           // now()가 todayDate와 다르면 today를 새 날로 옮기고 todayDate를 바꾼다. 그 뒤 reloadAll
  func pick(_ date: CalendarDate) async  // picked만 옮긴다. 보이는 달은 바꾸지 않는다
}
```

- `today`·`picked`·`manage`의 `onLocalChange`는 같은 클로저: `scheduler.localChangeHappened()`를 부르고 `pendingReload = Task { await reloadAll() }`. (`onLocalChange`는 쓴 뷰모델이 자기를 다시 읽기 전에 동기로 불린다. 겹쳐 읽는 것은 각 뷰모델의 `loadGeneration`이 막는다.)
- `SyncScheduler.reloadScreensOnFinishedRuns(day:month:manage:)`는 지운다. `RootView`가 `scheduler.forEachFinishedRun { await screens.reloadAll() }`를 건다.
- `RootView`는 `@State private var screens: AppScreens` 하나만 들고, `scenePhase`가 `.active`일 때 `scheduler.appBecameActive()`와 함께 `screens.refreshForToday()`를 부른다(`initial: true`라 처음 뜰 때의 읽기도 이것이 한다). 날짜 변경 알림(`.NSCalendarDayChanged`)에도 `refreshForToday()`를 건다. 로그인 시트는 그대로.
- 이 작업에서는 화면을 바꾸지 않는다: `DayView(model: screens.today, …)`를 계속 루트로 쓰고, `MonthView`는 `progress(on:)`에서 `done`/`total`만 꺼내 지금 숫자를 그대로 보인다.

- [ ] **Step 1:** 테스트 작성. 준비물은 `RootView` 미리보기와 같다(`AppEnvironment(mode: .test)`, `SyncScheduler(connection: EnvironmentSyncConnection(environment))`). 쓰기 뒤에는 `await screens.pendingReload?.value`.
  - `AppScreensTests.writeOnTodayReachesPickedAndMonth`: `now`를 2026-12-03으로 고정 → `today.addTodo` 후 `picked.snapshot`에 그 할 일이 있고 `month.progress(on: 12-03)?.total == 1`. `today.toggle` 후 `month.progress(on:)?.done == 1`.
  - `writeOnPickedReachesTodayAndMonth`: `picked`에서 `postpone(id, to: 12-04)` → `today.snapshot`에서 사라지고 `month.progress(on: 12-04)?.total == 1`, `12-03`은 사전에 없다.
  - `categoryColorChangeReachesMonth`: 카테고리 색을 `ManageViewModel`로 바꾸면 `month.progress(on:)`의 세그먼트 `colorHex`가 새 색.
  - `dayChangeMovesTodayButNotPicked`: `now`가 12-03을 주다가 12-04를 주게 바꾸고 `refreshForToday()` → `today.date == 12-04`, `todayDate == 12-04`, `picked.date == 12-03`.
  - `refreshOnSameDayKeepsDate`: 날짜가 같으면 `today.date` 그대로이고 저장소에 직접 넣은 할 일이 `today.snapshot`에 보인다(다시 읽었다).
  - `pickDoesNotMoveTheShownMonth`: `month`가 2027년 1월을 보이는 중에 `pick(2026-12-10)` → `month.year == 2027 && month.month == 1`, `picked.date == 12-10`.
  - `MonthViewModelTests.monthShowsDoneOverTotalPerDay`·`monthIgnoresCandidates`는 `progress(on:)`의 `done`/`total`로 단언을 고친다.
  - `DayViewModelTests.savingAVanishedTodoRaisesNoError`: 할 일을 읽어 둔 뒤 저장소에서 지우고 `save(from:to:)`(메모 변경) → `true`, `errorMessage == nil`, `todo(id:) == nil`. (지금 동작을 못 박는 테스트라 처음부터 통과한다.)
  - 코어의 `monthSummary`와 `monthSummaryExcludesCandidatesAndDeleted`를 지운다(쓰는 곳이 없어졌다).
- [ ] **Step 2:** 실패 확인 → **Step 3:** 구현.
- [ ] **Step 4:** 코어 테스트 + 앱 테스트 통과(Task 2의 테스트 포함), iOS 빌드 통과.
- [ ] **Step 5:** 커밋.

### Task 4: 공용 화면 조각과 iOS 탭 루트

**Files:** Create `ThinkTodo/Day/DayListView.swift`, `ThinkTodo/Views/{TodayScreen,CalendarScreen,ManageScreen,PhoneRoot}.swift` · Modify `ThinkTodo/Day/TodoRow.swift`, `ThinkTodo/Day/TodoDetailView.swift`, `ThinkTodo/Calendar/MonthView.swift`, `ThinkTodo/Views/RootView.swift` · Delete `ThinkTodo/Day/DayView.swift`

**Interfaces:** Consumes `AppScreens`, `ProgressRing`. Produces:

```swift
struct DayListView<Footer: View>: View {
  // iOS: 행은 NavigationLink(value: todo.id). 호스트가 navigationDestination(for: UUID.self)을 건다.
  init(model: DayViewModel, @ViewBuilder footer: () -> Footer = { EmptyView() })
  // macOS: 행을 누르면 selection에 id가 들어간다(List(selection:)).
  init(model: DayViewModel, selection: Binding<UUID?>, @ViewBuilder footer: () -> Footer = { EmptyView() })
}
struct TodoDetailView: View { init(model: DayViewModel, todo: Todo, onClose: @escaping () -> Void) }
struct MonthView: View { init(model: MonthViewModel, selected: CalendarDate, today: CalendarDate, onSelect: @escaping (CalendarDate) -> Void) }
struct TodayScreen: View { init(screens: AppScreens) }      // 플랫폼 공용 내용. 내비게이션 컨테이너는 루트가 준다
struct CalendarScreen: View { init(screens: AppScreens) }
struct ManageScreen: View { init(manage: ManageViewModel) } // iOS 전용: "카테고리", "루틴" 두 줄
struct PhoneRoot: View { init(screens: AppScreens) }
```

- `DayListView`가 `DayView`에서 가져오는 것: 카테고리별 섹션과 행(완료 토글, 왼쪽 스와이프 "내일로", 메뉴 "내일로"/"삭제", `onDelete`, `onMove`), "루틴 후보" 섹션, 빈 화면 안내(`isEmpty` 조건 그대로), 아래 `AddTodoField`, 오류 알림, 바탕색. `footer`는 목록의 마지막 줄로 그린다(구분선·배경 없음). iOS에서는 편집 모드 상태와 "순서 바꾸기"/"순서 바꾸기 끝내기" 툴바 버튼(`primaryAction`)을 이 뷰가 가진다.
- `DayListView`에서 빼는 것: `NavigationStack`, 전날/오늘/다음날 버튼, `…` 메뉴, `DayRoute`, `path.count` 감시, `scenePhase` 감시, `.task { load() }`(읽기는 전부 `AppScreens`가 한다). `MonthView`의 `.task`·`scenePhase`·`dismiss`도 뺀다.
- `TodoRow`: 메모가 있으면(`DayViewModel`과 같은 기준: 공백뿐이면 없음) 제목 오른쪽에 `note.text` 아이콘을 작게 붙이고 읽기 도구에는 "메모 있음"으로 읽힌다.
- `TodoDetailView`: `dismiss()` 대신 `onClose()`를 부른다. 미루기에 성공하면 `onClose()`. 저장 시점(`onDisappear`, 앱 비활성)은 그대로.
- `MonthView` 날짜 칸: 숫자 둘레에 `ProgressRing`(진행이 있는 날만), 오늘은 굵은 `accent` 숫자, `selected`는 숫자 뒤 옅은 원. 누르면 `onSelect(date)`만. 읽기 도구 문구 "12월 3일 목요일, 3개 중 1개 완료"와 헤더(이전 달, 달 이름 = 이번 달로, 다음 달)는 그대로. 칸 높이 44 안팎.
- `TodayScreen`: `DayListView(model: screens.today) { TodaySummarySlot() }`. 제목 "오늘 할 일", 그 아래 `screens.todayDate`의 "12월 1일 화요일"과 `완료/전체`(`DaySnapshot`의 개수 속성). `TodaySummarySlot`은 같은 파일의 `EmptyView`를 돌려주는 뷰이고 "2단계 요약 카드가 들어올 자리"라는 주석만 둔다.
- `CalendarScreen`(iOS 배치): 위 `MonthView(model: screens.month, selected: screens.picked.date, today: screens.todayDate) { date in Task { await screens.pick(date) } }`, 아래 `DayListView(model: screens.picked)`. 제목은 고른 날 "12월 3일 목요일". 달력은 내용 높이만 차지하고 나머지는 목록.
- `PhoneRoot`: `TabView` 4탭 — "오늘"(`checklist`), "달력"(`calendar`), "관리"(`folder`), "설정"(`gearshape`). 탭마다 자기 `NavigationStack`. 오늘·달력 스택은 `navigationDestination(for: UUID.self)`로 `TodoDetailView(model:todo:onClose:)`를 민다(`onClose`는 스택에서 하나 빼기). 관리 탭은 `ManageScreen` → `CategoryListView`/`RoutineListView`, 설정 탭은 `SettingsView`.
- `RootView`는 이 작업에서 두 플랫폼 모두 `PhoneRoot(screens:)`를 루트로 쓴다(맥은 Task 5에서 바꾼다).

- [ ] **Step 1:** 구현(뷰라서 단위 테스트는 없다. 동작은 Task 3의 뷰모델 테스트가 잡는다).
- [ ] **Step 2:** 앱 테스트 통과, iOS 빌드 통과.
- [ ] **Step 3:** iOS 시뮬레이터 확인(서브에이전트가 보고 통과/실패와 본 값을 보고): 탭 4개 이동 · 오늘 탭에서 추가·완료·내일로·삭제·순서 바꾸기·후보 수락/건너뛰기 · 달력에서 날짜를 눌러도 화면이 안 닫히고 아래 목록만 바뀜 · 완료하면 그 날 링이 바로 바뀜 · 다 한 날 링이 닫힘 · 두 카테고리를 완료한 날 색이 섞임 · 달을 넘겨도 고른 날 유지 · 상세에서 메모 저장 후 행에 메모 표시 · 작은 화면(iPhone SE 급)에서 달력 아래 목록이 3줄 이상 보임.
- [ ] **Step 4:** 커밋.

### Task 5: macOS 사이드바와 오른쪽 상세 칸

**Files:** Create `ThinkTodo/Views/MacRoot.swift` · Modify `ThinkTodo/Views/RootView.swift`, `ThinkTodo/Views/CalendarScreen.swift`, `ThinkTodo/Day/TodoDetailView.swift`

**Interfaces:** Consumes Task 4 전부. Produces `struct MacRoot: View { init(screens: AppScreens) }`(macOS 전용), `enum AppSection: Hashable { case today, calendar, categories, routines, settings }`.

- `RootView`: iOS는 `PhoneRoot`, macOS는 `MacRoot`. 로그인 시트·`scenePhase`·동기화 뒤 다시 읽기는 `RootView`에 그대로 둔다(창 전체).
- `MacRoot`: `NavigationSplitView` 2열. 사이드바는 오늘 / 달력 / 카테고리 / 루틴, 맨 아래 설정. 처음 고른 섹션은 오늘. 창 최소 크기 1000×600(네 칸이 항상 들어가게 — 설계의 "좁으면 상세부터 접힌다"는 이 최소 크기로 대신한다).
- 오늘: `TodayScreen`의 목록을 `DayListView(model:selection:)`로 그리고 `.inspector(isPresented:)`에 `TodoDetailView`. 달력: 왼쪽 `MonthView`(칸 너비에 맞춰 커짐, 최소 320), 오른쪽 고른 날 `DayListView(model:selection:)`(최소 280), 상세는 같은 `.inspector`(너비 280~420). 카테고리·루틴·설정: 기존 화면을 그대로 넣는다(편집 시트 유지).
- 상세 칸 규칙:
  - 칸의 `TodoDetailView`에 `.id(선택한 todo.id)`를 붙인다. 다른 할 일을 고르면 앞 뷰가 사라지며 저장하고, 새 뷰는 새 값으로 시작한다.
  - 고른 id가 `model.todo(id:)`에서 없어지면(삭제, 미루기, 동기화) 선택을 지우고 칸을 닫는다.
  - 달력에서 다른 날을 고르거나 섹션을 바꾸면 선택을 지운다.
  - `onClose`는 선택 지우기.
  - 칸 안에는 내비게이션 바가 없으므로 macOS에서는 미루기 메뉴(`PostponeMenu`)와 닫기 버튼을 상세 내용 위쪽에 둔다.

- [ ] **Step 1:** 구현.
- [ ] **Step 2:** 앱 테스트 통과(macOS 빌드 포함), iOS 빌드 통과.
- [ ] **Step 3:** 커밋.

### Task 6: 회귀 확인과 기록

- [ ] **Step 1:** 총괄이 직접 다시 돌린다: 코어 테스트, 앱 테스트, iOS 빌드. iOS 시뮬레이터에서 Task 4 Step 3 목록 중 탭 이동·링 갱신·메모 저장을 다시 본다.
- [ ] **Step 2:** 회귀 목록을 하나씩 확인해 ledger에 적는다: 완료 · 내일로 · 삭제 · 순서 바꾸기 · 루틴 후보 · 고친 칸만 저장(`DayViewModelTests`, `ManageViewModelTests` 통과) · 로그인 요청 시트(`RootView`에 남아 있음) · 맥 단일 창(`ThinkTodoApp.swift` 불변).
- [ ] **Step 3:** 사용자가 Mac에서 확인할 목록을 ledger에 남긴다(에이전트는 맥 앱을 조작하지 않는다):
  1. 오늘에서 할 일 A를 골라 메모를 고치다가 B를 고름 → A에 메모가 저장되고 B의 제목·메모는 그대로.
  2. 상세가 열린 할 일을 삭제하거나 내일로 보냄 → 칸이 닫히고 오류 알림이 없다.
  3. 달력: 날짜를 고르면 가운데 목록이 바뀌고, 완료하면 링이 바뀐다. 창을 넓히면 달력이 커진다.
  4. 사이드바 다섯 줄 이동, 카테고리·루틴 편집 시트, 설정.
  5. 옮겨 온 카테고리(팔레트 밖 색)가 카테고리 목록과 링에 제 색으로 보인다(M2 적재 뒤).
- [ ] **Step 4:** 기록(묶음 3이 `main`에 커밋된 뒤, 브랜치를 그 위로 올리고 나서 쓴다): ledger에 이 작업의 줄을 추가하고 결과를 적는다. `ai-workflow.md`에 무엇을 맡겼나 → 왜 → 실제로 어땠나. 구현 중 설계와 달라진 결정이 있으면 `thoughts.md`에 추가. 커밋.
