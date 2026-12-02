# 맥 화면 다듬기 구현 계획 (2026-12-02)

브랜치 `claude/mac-polish-impl-d67086` (위젯 브랜치 `claude/widget-impl-20a497`에서 갈라짐).
설계 문서 `docs/superpowers/specs/2026-12-02-mac-polish-design.md`는 아직 `claude/mac-redesign-5404b7`에 없다(2026-12-02 확인). 총괄이 "디자인 확정"을 알리면 병합해 들여오고, 아래 2부의 "고칠 곳"을 설계 값으로 확정한다. 그 전에는 2부 코드를 건드리지 않는다.

## 1부. 날짜가 하루 앞으로 보인 문제 — 조사 결과 (코드 수정 없음)

증상: 한국 시간 12월 2일(수)에 가운데 칸 제목 "12월 3일 목요일", 부제 "내일 · 할 일 없음".

### 결론

"오늘" 계산이 틀린 것이 아니다. 화면은 `todayDate = 12/2`, `picked.date = 12/3` 상태다.

- `TodayColumnText.title`은 `date == today`면 "오늘"을 쓴다. 앱이 3일을 오늘로 알았다면 제목이 "오늘"이어야 한다.
- 부제의 "내일"은 `date == today + 1`일 때만 나온다. 즉 앱은 오늘을 2일로 알고 있었다.

고른 날(`picked`)이 하루 앞에 있었고, 원인은 코드만으로 확정하지 못했다. 재현 테스트도 쓰지 않았다(틀린 동작을 코드에서 찾지 못했으므로 실패하는 테스트를 만들 수 없다).

### 확인한 것

| 가설                                      | 확인                                                                 | 결과                                                                    |
| ----------------------------------------- | -------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| UTC 날짜를 섞어 썼다                      | `CalendarDate.today(in:now:)`와 모든 호출처                          | 전부 현지 시간대. KST에서 UTC를 쓰면 하루 **늦게** 틀리므로 방향도 반대 |
| 자정을 넘겨 오늘이 안 옮겨졌다            | `RootView`의 scenePhase·`NSCalendarDayChanged` → `refreshForToday()` | 이 경우는 "어제"가 나온다. 방향 반대                                    |
| 앱 시작 때 오늘과 고른 날이 다르게 잡혔다 | `AppScreens.init`                                                    | `now()`를 한 번만 읽어 today·picked·week·month·feeds에 같이 넣는다      |
| 달력 격자가 날짜를 하루 밀어 그린다       | `MonthView`의 `first.isoWeekday % 7` 빈칸, 셀 → `pick`               | 일요일 시작 격자와 날짜가 맞는다                                        |
| 딥링크가 날짜를 잘못 읽는다               | `AppDeepLink`, `TodayLink.day`                                       | `yyyy-MM-dd`를 그대로 `CalendarDate`로 읽는다                           |
| 위젯이 오늘을 다르게 안다                 | `TodayTimeline.slots`, 기존 테스트                                   | 같은 `CalendarDate.today`                                               |

"오늘"을 구하는 곳(맥·iOS·위젯)은 이미 한 방식(`CalendarDate.today`, 현지 시간대 그레고리력)이다. `AppScreens`를 거치지 않고 `.today()`를 직접 부르는 곳(`MonthViewModel.goToThisMonth`, `DayViewModel.goToToday`, `TodoDetailView`의 미루기 메뉴, `ManageViewModel.newRoutineDraft`)이 있지만 값이 같아 이 증상의 원인이 아니다. 원인이 아닌 곳을 고치면 증상 수정이라 건드리지 않았다.

### 고른 날을 옮기는 경로 (전부 명시적 동작)

1. 사이드바 달력의 날짜 클릭
2. 가운데 칸 머리의 `‹ ›`
3. ⌘←/→ (⌥와 함께면 한 주) — `BoardKeyMonitor`
4. 위젯 딥링크 `thinktodo://day/<날짜>` — 대형 위젯 달력에서 3일을 고르면 `SelectedDay`가 1시간(또는 자정까지) 남고, 그 사이 위젯 목록 머리나 빈 곳을 누르면 설계대로 앱이 3일로 열린다

`DayViewModel.moveDay`/`goToToday`는 호출처가 없다.

### 확인하지 못한 것

- 앱 실행이 금지라, 글 칸에 커서가 있을 때 ⌘→가 `firstResponder is NSText` 판정으로 실제로 걸러지는지 화면에서 보지 못했다. 걸러지지 않으면 "줄 끝으로 이동"하려던 ⌘→가 날짜를 하루 넘긴다(가장 의심스러운 경로).

### 사용자에게 물은 것 (총괄에 전달함)

1. 그때 사이드바 큰 숫자가 02였나 03이었나, 달력의 초록(오늘) 숫자가 2였나 3이었나
2. 앱을 켜자마자 3일이었나, 쓰다 보니 바뀌었나
3. 위젯(특히 대형에서 3일을 누른 뒤)으로 앱을 열었거나 `›`·⌘→를 눌렀나

답에 따라: 큰 숫자가 03이었으면 "오늘" 인식 문제로 다시 본다. 02였고 ⌘→가 의심되면 `BoardKeyMonitor`의 글 칸 판정을 재현 테스트로 잡는다. 위젯이면 설계대로의 동작이라 설계 쪽 결정(앱으로 열 때는 오늘로 열지)이 필요하다.

### 사용자 답과 그 뒤 조치 (2026-12-02)

사용자 답: 당시 사이드바 숫자는 기억나지 않고 지금은 정상이다. "12월 3일 목요일"에 "오늘"이라고 적혀 있었다. 직전에 한 동작은 없다(위젯, ⌘→, `›`, 달력 클릭 모두 아님).

- "오늘"이라고 적힌 것: 제목은 고른 날이 오늘일 때만 "오늘"이 되므로 날짜 제목과 함께 나올 수 없다. 날짜 제목 옆에 있던 "오늘"은 날 이동 단추 `‹ 오늘 ›`의 가운데 단추다. 다른 날을 보는 중에도 글이 "오늘"이라 그 날짜의 이름표로 읽혔다.
  - 고침: 다른 날을 보는 중이면 단추 글을 "오늘로"로 쓴다(`TodayColumnText.returnButtonTitle`, `PickedDayColumn.dayControl`). 오늘을 보는 중이면 지금처럼 "오늘"이고 눌리지 않는다. 테스트 `returnButtonNamesTheMoveWhenAnotherDayIsShown`을 먼저 쓰고 실패를 본 뒤 고쳤다.
- 조작 없이 고른 날이 바뀌는 경로를 다시 찾았다: 고른 날을 저장·복원하는 곳 없음(`@SceneStorage` 없음, `@AppStorage`는 곁 칸 선택 하나뿐). 앱은 위젯의 `SelectedDay`를 읽지 않는다(딥링크로만 받는다). `screens.pick`/`open` 호출처는 달력 셀, `‹ ›`, "오늘" 단추, ⌘T, 키 모니터, 딥링크뿐이다. 자동 경로는 없다.
- 새로 켜면 고른 날은 항상 오늘이다(`AppScreens.init`). 이미 그렇게 되어 있어 코드는 그대로 두고 테스트 `startsWithTodayPicked`로 고정했다.
- 남은 의심: 고른 날이 3일이 된 계기는 끝내 확정하지 못했다. 의식하지 못한 `›` 클릭이나 ⌘→(글 칸 밖에서)일 가능성이 남는다. 앱을 끄지 않고 앞으로 다시 가져올 때 고른 날을 오늘로 되돌리지는 않는다(설계: 고른 날 유지). 이것을 바꿀지는 설계 결정이다.

### 디자인 세션에 넘길 메모

고른 날이 오늘이 아닐 때 제목에는 날짜만 크게 나오고 "내일"은 작은 부제라, 오늘 날짜로 읽기 쉽다. 오늘이 아닌 날을 보고 있음을 더 드러낼지는 디자인 결정이다.

## 2부. 맥 화면 다듬기 — 고칠 곳 (설계 확정 전 초안)

공통 제약: iOS 화면은 바뀌지 않는다. 두 플랫폼이 같이 쓰는 뷰(`QuickAddField`, `CategoryChip`, `TodoDetailView`, `CategoryListView`, `RoutineListView`, `SettingsView`, `DesignTokens.Typography`)는 `#if os(macOS)` 분기나 맥 전용 값으로만 바꾼다.

### ① 추가 줄: 카테고리를 한 번에 고르기, padding 늘리기

- 지금: `Components/CategoryChip.swift`가 `Menu { Picker("카테고리", …) }`다. 맥의 `.borderlessButton` 메뉴에서 `Picker`가 하위 메뉴("카테고리 ›")로 그려져 두 단계가 된다.
- 고칠 곳: 맥에서는 `Picker` 대신 선택 항목을 메뉴에 바로 놓는다(`ForEach` + `Button`/`Toggle`로 체크 표시). iOS는 지금 그대로. 목록 내용은 계속 `AddCategory.options(from:)`.
- 같은 문제가 있는지 볼 곳: `CategoryPickerRow`(상세의 카테고리 줄, `Picker`를 같은 방식으로 쓴다고 주석에 적혀 있음), `QuickMemoForm`.
- padding: `Views/Mac/PickedDayColumn.swift`의 `QuickAddField` 둘레(`.horizontal md`, `.bottom xs`)와 `Components/AppFields.swift`의 캡슐 안쪽(`CategoryChip.label`의 leading `sm`/trailing 10, 입력 칸 leading `sm`). 값은 설계를 따른다.
- 테스트: 메뉴 항목 구성은 뷰라 단위 테스트 대상이 아니다. `AddCategory` 규칙이 바뀌면 그 테스트만.

### ② 할 일 상세: 모달 또는 다듬은 패널

- 지금: `Views/Mac/MacDetailSlot.swift`가 오른쪽 칸에 `TodoDetailView(model:todo:onClose:)`를 `.id(todo.id)`로 넣는다. 칸 폭은 `MacLayout.wideDetailWidth 320` / `compactDetailWidth 300`, 상세가 열리면 `MacLayout.make(width:hasSelection:)`가 칸 구성을 바꾼다.
- 모달로 가면: `MacRoot`에서 `selection`을 `.sheet(item:)`로 띄우고 `MacDetailSlot`과 `MacLayout`의 상세 칸 분기(`hasSelection`)를 걷어낸다 → `MacLayout` 테스트가 같이 바뀐다. 저장은 `TodoDetailView`의 `onDisappear`가 맡고 있어 시트가 닫힐 때도 그대로 돈다(확인 필요: 시트 dismiss에서 `onDisappear` 순서, 삭제 중 플래그).
- 패널을 다듬으면: `TodoDetailView`의 맥 분기(`InspectorHeader` + `form`)와 칸 폭만 바꾼다.
- 어느 쪽이든 선택이 사라지는 경우(`AppScreens.todo(for:)`가 nil)에 스스로 닫히는 동작은 유지한다.

### ③ 카테고리·루틴·설정을 모달로

- 지금: `Views/Mac/MacRoot.swift`의 `MacPane { board, categories, routines, settings }`가 본문을 `MacManagePane`으로 갈아 끼운다. `MacTopBar`의 아이콘이 `onShow(pane)`을 부른다. `MacManagePane`이 제목·뒤로·추가 버튼을 두고 `addToken`으로 목록의 "추가"를 올린다.
- 고칠 곳: `MacPane`을 본문 전환이 아니라 시트 상태로 바꾼다(`@State var sheet: MacPane?` → `.sheet(item:)`). 보드는 항상 뒤에 남는다. `MacManagePane`은 시트 머리(제목, 닫기, 추가)로 고쳐 쓰거나 걷어낸다. `MacTopBar`의 `brand` 톤 표시는 시트가 열린 동안만.
- 주의: 목록 안에서 이미 `.sheet(item: $editing)`로 편집 화면(`CategoryEditView` 최소 400×220, `RoutineEditView`)을 띄운다. 시트 위의 시트가 되므로 설계가 정한 방식(편집을 같은 시트 안에서 밀어 넣기 등)을 따른다. 빠른 메모 시트(폭 400)와 동시에 열리지 않게 한다.
- 시트 크기: `SettingsView`는 `ManageListStyle.maxContentWidth`로 폭을 제한하고 있다. 시트의 고정 폭·높이는 설계 값.
- 키: ⌘, (설정) 등 기존 단축키가 `pane`을 바꾸는 곳을 같이 옮긴다. `BoardKeyMonitor`는 시트가 떠 있을 때 날짜 이동을 하지 않아야 한다(1부의 의심 경로와 같은 판정이라 함께 본다).

### ④ 오늘 칸 대 (읽을거리+채용) 비율

- 지금: `Board/MacLayout.swift`가 사이드바 300, 읽을거리 320, 채용 300(좁으면 곁 칸 300)을 고정 폭으로 주고 나머지를 오늘 칸에 준다. 그래서 창이 넓을수록 오늘 칸만 커진다(창 1920에서 오늘 약 1240 대 곁 620).
- 고칠 곳: `MacLayout.widths(windowWidth:)`에서 사이드바를 뺀 나머지를 설계 비율(6:4~6.5:3.5)로 나눈다. 곁 칸에는 최소·최대 폭을 두고, `todayMinWidth 360`·`minWindowWidth 1000`·`wideMinWidth 1440` 경계에서 값이 튀지 않게 한다.
- 테스트 먼저: `MacLayout` 테스트에 창 폭별 비율 기대값(1000, 1440, 1920, 2560)을 추가하고 실패를 본 뒤 고친다.

### ⑤ 글자 크기 키우기

- `DesignTokens.Typography`는 iOS와 같이 쓴다. 맥만 키우려면 맥 전용 값(또는 `Density` 분기)을 둔다. 토큰 자체를 바꾸면 iOS가 바뀐다.
- 달력의 작은 글자: `Calendar/MonthView.swift:27` 요일 글자 `Typography.micro`(caption2), `Components/CalendarDayCell.swift:251, 258, 272`의 고정 11pt, `Views/Mac/MacSidebar.swift`의 `calendarCellHeight 46`과 `caption` 문구(60, 134, 187행).
- 그 밖의 맥 화면 작은 글자: `Views/Mac/Reading/*`(`micro`, `caption`, 고정 9·11pt), `Views/Mac/Jobs/JobRow.swift`·`JobsColumn.swift`(`micro`, `caption`), `PickedDayColumn.swift:189`, `MacBoardSupport.swift:133`, `MacDetailSlot.swift:18`.
- `CalendarDayCell`과 `MonthView`는 iOS 달력도 쓴다. 크기를 인자로 받게 하거나 맥 분기를 둔다. 셀 높이를 키우면 사이드바 달력 상자 높이가 늘어 아래 상자가 밀리는지 본다(화면 확인 불가 항목).

### 진행 순서

1. 총괄의 "디자인 확정" 알림 → `git merge claude/mac-redesign-5404b7` → 설계 문서를 읽고 이 문서의 ①~⑤를 설계 값으로 고쳐 쓴다.
2. ④(테스트 가능한 순수 계산)부터 TDD로. 이어 ①, ⑤, ③, ② 순(② 모달 여부가 `MacLayout`을 다시 건드리므로 ④ 다음에 방향만 먼저 확정).
3. 구현은 `sonnet-coder`, 항목별 커밋. 끝 기준 세 가지(코어 `swift test`, 맥 `xcodebuild test`, iOS 시뮬레이터 빌드)를 직접 돌린다. 시작 기준: 코어 346, 맥 830.
4. `opus-reviewer` 전체 리뷰 1회 → 수정 → Sonnet diff 범위 재리뷰.
5. 최종 보고: 커밋 목록, 테스트 수치, 설계와 달라진 곳, 화면을 보지 못해 확인 못 한 것.

### 화면을 보지 못해 확인할 수 없는 것 (미리 적어 둠)

- 메뉴가 실제로 한 단계로 열리는지, 시트 위 시트의 모양, 글자를 키운 뒤 잘림·줄바꿈, 비율을 바꾼 뒤 좁은 창에서의 모습.
