# 디자인 적용 계획 겸 원장 (2026-12-01)

브랜치 `claude/apply-design-3af838` (기준 `5b87dcf`). 새 테마(`DesignTokens.Palette/Space/Radius/Size/Typography/ColorMath`)와 `app/ThinkTodo/Components/`를 모든 화면과 위젯에 입힌다. 동작은 그대로 둔다.

## 공통 규칙 (모든 구현 브리프에 그대로 넣는다)

- 고치지 않는다: `server/`, `tools/`, `docs/`(이 파일 제외), `app/Packages/ThinkTodoCore`, `thoughts.md`, `ai-workflow.md`, 뷰모델·동기화 로직(읽기 전용 계산 속성 추가만 허용).
- 시뮬레이터는 UDID로만 지정한다. `booted` 금지. TT-Screens `63581244-7567-4870-AD2F-CDC5BAA8CD9A`(SE 375×667), iPhone 17 Pro `D55AD94D-99F7-497F-873F-D4CAD600125F`. iPhone 17(`19B255A8…`)은 건드리지 않는다.
- macOS 앱을 띄우지 않는다. 맥은 빌드와 테스트만.
- 커밋·push·병합은 구현 에이전트가 하지 않는다(메인이 테스트 후 커밋).
- 테스트: `cd app && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -scheme ThinkTodo -destination 'platform=macOS' 2>&1 | tail -30`
- iOS 빌드: `xcodebuild build -scheme ThinkTodo -destination 'platform=iOS Simulator,id=63581244-7567-4870-AD2F-CDC5BAA8CD9A'`
- 글자를 보이는 동작은 `AppAction` 중 "편집", "완료", "미루기"뿐. 나머지 `AppAction`은 아이콘만(접근성 레이블 유지). 저장·취소·확인·연결 확인 같은 일반 버튼은 글자를 그대로 둔다.
- 터치 영역 44pt, 글자색은 `Palette` 것만. `textMuted`는 canvas/surface/raised 위에서만. brand `#43654B`는 꽉 찬 면에만, 글자·아이콘은 `brandBright`.

## 옛 → 새 토큰 대응

| 옛 이름                                                                       | 새 값                                                                                          | 비고                                                                   |
| ----------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------- |
| `DesignTokens.background`                                                     | `Palette.canvas`                                                                               | 선택 행 바탕은 `Palette.selection` 계열(ListRowFrame이 그린다)         |
| `DesignTokens.accent` (앱 tint)                                               | `Palette.navTint`                                                                              | `ThinkTodoApp`                                                         |
| `accent` (오늘 날짜)                                                          | `CalendarDayCell`의 isToday(= `Palette.highlight`)                                             |                                                                        |
| `accent` (http 경고 글자)                                                     | `Palette.highlight`                                                                            | 경고 뜻 유지                                                           |
| `accent` (추가 버튼, 후보 아이콘, 요일 캡슐, 스와이프 tint, 위젯 미완료 체크) | 컴포넌트가 정함 / 요일 캡슐은 `Palette.brand` 면 + `onBrand` 글자 / 스와이프는 `Palette.brand` |                                                                        |
| `DesignTokens.done`                                                           | `Palette.done`(= brandBright). 행 체크는 카테고리 색(`CheckToggle`)                            |                                                                        |
| `DesignTokens.ringTrack`                                                      | `Palette.ringTrack`(있으면) 또는 컴포넌트 기본값                                               |                                                                        |
| `DesignTokens.uncategorized`                                                  | `Palette.uncategorized`로 옮김(값 `#8E8E93` 유지)                                              | `categoryMarkColor` 폴백                                               |
| `DesignTokens.categoryColor(forHex:)`                                         | 글자 `categoryTextColor(forHex:on:)`, 점·체크 `categoryMarkColor(forHex:on:)`                  | 삭제                                                                   |
| `DesignTokens.Spacing.small/medium/large`                                     | `Space.xs/md/xl`                                                                               | 삭제                                                                   |
| `categoryPalette`, `CategoryColor`, `rgb(fromHex:)`, `colorScheme`            | 그대로 둔다                                                                                    | 기능 값(저장되는 hex, 다크 고정). hex 문자열은 한 글자도 바꾸지 않는다 |

마지막 확인 grep:
`grep -rnE 'DesignTokens\.(background|accent|done|ringTrack|uncategorized|Spacing|categoryColor\()' app --include='*.swift'` → 0건
`grep -rnE '"(한다|건너뛴다|순서 바꾸기[^"]*|확인해 주세요)"' app --include='*.swift'` → 0건

## 묶음별 계획

### 1. 토큰 (커밋 1)

전 파일(위젯·테스트 포함)을 위 표대로 1:1 치환, 옛 이름 삭제, `ProgressRing.swift` 삭제는 달력 묶음에서. 루트 `.tint(Palette.navTint)`. 테스트의 옛 이름 참조를 새 이름으로.
DEBUG 전용 데모 데이터(`-seedDemo` 실행 인자, 저장소가 비었을 때만): 카테고리 3개 + 미분류, 오늘 할 일 8개 안팎(완료 섞임, 메모 2개), 이번 달 다른 날 6일 이상에 할 일, 루틴 2개(오늘 후보로 뜨는 것 1개). 스크린샷용. Release에 들어가지 않는다.

### 2. 오늘·하루 목록 (커밋 2)

- `DayListView`: `List` 유지(스와이프·`onMove`·`onDelete`·선택 그대로). 섹션 머리글 = 바탕 번짐 래퍼 안의 `CategorySectionHeader`(색 글자, `완료/전체`, 미분류). 후보 섹션 머리글 "루틴 후보"도 같은 모양.
- `TodoRow`: `ListRowFrame` + `CheckToggle`(카테고리 색) + 제목 + `MemoIndicator`. 행 인셋·구분선은 목록 쪽에서 정리.
- `CandidateRow`: `IconButton(.routineAdd)` / `IconButton(.routineSkip)`.
- `AddTodoField`: text·포커스를 가진 래퍼로 남기고 안을 `QuickAddField`로. 추가 뒤 포커스 유지.
- 툴바: `AppAction.reorder`/`.reorderDone` 글자("편집"/"완료").
- 스와이프: 앞쪽 내일로(아이콘), 뒤쪽 삭제(아이콘). 컨텍스트 메뉴: iOS는 아이콘만, 맥은 글자 유지(맥 메뉴의 아이콘 전용 항목은 확인 불가).
- `PostponeMenu` → 내일로 `IconButton` + "미루기" 버튼(날짜 시트). 시트 제목 "미루기".
- `TodayScreen` 머리: 큰 제목 "오늘", 날짜, `완료/전체`를 `Typography.display/title` + 넉넉한 여백.
- 빈 상태·알림 문구는 문구 묶음에서.

### 3. 달력 (커밋 3)

- `MonthView` 칸 = `CalendarDayCell(.ratioBelow)`, 높이 54. 버튼에 `.accessibilityElement(children: .ignore)` + 기존 문구("12월 3일 목요일, 3개 중 1개 완료").
- `ProgressRing.swift` 삭제(`RingGradient`는 남는다).
- SE: 6주 달(2027년 1월)에서 목록이 3줄 미만이면 `DayListView`에 `header` 슬롯을 더해 달력을 목록 첫 행으로 넣어 함께 스크롤(iOS만). 맥은 HStack 유지.
- 달 머리: `IconButton`(이전·다음), 제목 `Typography.heading`.

### 4. 상세 (커밋 4)

`TodoDetailView`: `Form` → `ScrollView` + `SurfaceCard`. 제목 `UnderlineField`, 카테고리 Picker(카드 안 행), 메모 `MemoField`. 아래에 내일로(아이콘)·"미루기"·삭제(아이콘). 삭제는 저장을 건너뛰고 닫는다(고친 칸이 있어도 "이미 삭제된 할 일" 알림이 뜨지 않게 뷰 플래그). 맥 닫기는 `IconButton(.close)`.

### 5. 관리·설정 (커밋 5)

- 카테고리 목록: 카드 안 행(색 점 `categoryMarkColor` + 이름), 추가는 `IconButton(.add)`. 편집 시트: `UnderlineField` + 색 고르기(44pt 원, 선택 표시).
- 루틴 목록: 제목 + 요약, 카테고리 색 점. 편집 시트: `UnderlineField`/`MemoField`, 요일 캡슐(44pt), 시작일, 켜기.
- 설정: 카드 3개(서버, 동기화, 알림). 주소 `UnderlineField`(URL 키보드·자동 대문자 끔 유지), 키는 가린 입력(`UnderlineField`에 secure 변형 추가), 버튼 `.app(.primary/.secondary/.destructive)`. 문구 뜻 유지.

### 6. 루트·위젯 (커밋 6)

- `PhoneRoot`: 바탕 canvas, 탭 바 tint. `MacRoot`: `SidebarRowLabel`. `StartupErrorView`: canvas + Typography.
- 위젯: `TodayEntry.Row`에 `colorHex: String?` 추가(만드는 쪽·`TodayWidgetLogicTests` 맞춤). 체크 색 = `categoryMarkColor(forHex:on: 위젯 바탕)`, 완료 글자 `textMuted`.

### 7. 문구 (커밋 7)

"전 → 후" 표를 아래 원장에 적고 한 번에 바꾼다. 뷰모델 오류 문구는 두는 쪽.

### 8. 리뷰·시각 점검

`opus-reviewer` 1회 → 수정 → Sonnet diff 재확인. 스크린샷 `design-gallery/applied/`(SE, 17 Pro). 시각 판정은 서브에이전트.

## 원장 (확정한 사실·결정)

- 2026-12-01: 공유 메모에 시드 방법 없음 → DEBUG `-seedDemo` 추가로 정함(양쪽 시뮬레이터에 같은 데이터, 반복 가능).
- 커밋 `ca768c3` 토큰 묶음(테스트 281). `Palette.ringTrack`은 없어 링 트랙은 `Palette.line`, 선택은 `selectedFill`.
- 커밋 `da916cf` 하루 목록·달력(테스트 285). SE 측정: 5주 달 1줄, 6주 달(2027-01) 0줄 → iOS는 `DayListView(header:)`로 달력과 목록 함께 스크롤. 맥은 HStack 유지.
- iOS 컨텍스트 메뉴는 `.iconOnly`를 무시한다 → 글자+아이콘. 삭제 스와이프 바탕은 `dangerSoft`(흰 아이콘 대비). `QuickAddField`에 `focus:` 선택 인자 추가. `-seedDemo`는 서버 주소가 있으면 넣지 않는다.
- 다시 시드: `simctl terminate/uninstall <UDID> com.thinkmuk.thinktodo` → install → `launch <UDID> com.thinkmuk.thinktodo -seedDemo`. iOS 빌드 산출물은 스크래치 `dd-ios`.
- 2026-12-01: `DayProgressRing`은 이미 `RingGradient`를 쓴다. 컴포넌트 수정 불필요.
- 커밋 `93bbe86` 상세·관리·설정(테스트 286). 새 파일 `Components/FormRows.swift`, `Manage/ManageListParts.swift`. `UnderlineField(isSecure:)` 추가.
- 미루기 시트는 `.large`(SE에서 `.medium`이 날짜 줄을 자른다). 상세의 동작 줄(내일로·미루기·삭제)은 카드 아래 한 줄, 삭제는 `isDeleting` 플래그로 저장을 건너뛴다(실패하면 되돌리고 화면 유지).
- 편집 시트의 취소·저장은 툴바에 `.app(.plain/.secondary, .compact)`. 카테고리 스와이프 삭제는 확인 대화상자가 뒤따라 `role: .destructive`를 쓰지 않는다.
- "글자 셋뿐" 규칙은 `AppAction` 동작에만 적용한다(저장·취소·확인·연결 확인은 글자 유지).
- 열린 것(루트·위젯 묶음에서 처리): `CategoryPickerRow` 메뉴 터치 영역이 44pt 미만, 상세에서 삭제·미루기 실패 알림이 목록 쪽에만 붙어 있음.
- 확인 못 한 것: 맥의 모든 시각, 동기화 카드·키 지우기·연결 확인 문구(시드에 서버·키 없음), 알림 권한 없음 문구.
- 루트·위젯·문구 묶음(테스트 287). `TodayEntry.Row.colorHex` 추가. iOS `CategoryPickerRow`는 `Menu` + 직접 그린 레이블(행 전체가 눌림), 맥은 `Picker(.menu)` 유지. 상세의 오류 알림은 재현하지 못해 그대로 둠.
- 옛 문구 grep은 `app/Packages`(코어 테스트 주석 1건, 고치지 않는 곳) 밖에서 0건.

### 문구 전 → 후

| 곳                                     | 전                                                     | 후                                                          |
| -------------------------------------- | ------------------------------------------------------ | ----------------------------------------------------------- |
| 알림 제목(하루 목록, 달력, 관리, 설정) | 확인해 주세요                                          | 문제가 생겼어요                                             |
| 하루 목록 빈 상태                      | 할 일 없음                                             | 할 일이 없어요                                              |
| 위젯 빈 상태                           | 오늘 할 일 없음                                        | 오늘 할 일이 없어요                                         |
| 카테고리 빈 상태                       | 카테고리 없음                                          | 카테고리가 없어요                                           |
| 루틴 빈 상태                           | 루틴 없음                                              | 루틴이 없어요                                               |
| 설정 동기화                            | 올리지 못한 변경                                       | 아직 올리지 못한 변경                                       |
| 설정 동기화                            | 동기화한 적 없음                                       | 아직 동기화하지 않았어요                                    |
| 설정 동기화                            | 서버가 받지 않은 변경이 있어 올라가지 않고 있습니다.   | 서버가 거절한 변경이 있어 동기화가 멈춰 있습니다.           |
| 시작 오류, 위젯                        | 저장소를 열 수 없습니다                                | 저장소를 열지 못했어요                                      |
| 설정 키 입력 자리 글자                 | 저장된 키가 있습니다                                   | 저장된 키가 있어요                                          |
| 카테고리 삭제 확인                     | 이 카테고리의 할 일은 지워지지 않고 미분류로 보입니다. | 이 카테고리에 있던 할 일은 지워지지 않고 미분류로 남습니다. |
| 알림 설명                              | …알립니다. 앞으로 7일까지 걸어 둡니다.                 | …알려 줍니다. 앞으로 7일 치까지 미리 예약해 둡니다.         |

### 리뷰와 마무리 (2026-12-01)

- 커밋 `a5aec25` 루트·위젯·문구, `4e0583f` 리뷰 수정 + 스크린샷 28장(`design-gallery/applied/`).
- `opus-reviewer` 1회: 불변 조건 위반 없음. 고친 것: 달력 칸·카테고리 행·할 일 행 버튼 특성, 스와이프 버튼 `Label`, 달력 알림을 `CalendarScreen`으로, 데모 시드의 서버 판정, 오늘 머리 `.isHeader`.
- 고치지 않은 지적: 상세에서 삭제는 됐지만 다시 읽기가 건너뛰어지면 화면이 남는 경우(뷰모델 `delete`가 성공 여부를 돌려줘야 해 범위 밖), 갤러리 테스트의 `isSecure` 확인과 중복 헬퍼.
- 시각 점검 뒤 고친 것: iOS 툴바 글자 버튼은 바탕 없이 글자만(`toolbarTextButton`, 시스템 유리 캡슐과 두 겹이 되던 것), 설정 화면에 관리와 같은 큰 머리(`LargeTitleHeader`), 작은 위젯은 `ViewThatFits`로 머리 아래 4줄이 들어가면 4줄, 아니면 3줄.
- 마지막 검증: 맥 테스트 287, 코어 253, iOS 시뮬레이터 빌드 성공, 옛 토큰 0건, 옛 문구는 코어 테스트 주석 1건뿐.

### 마지막 다듬기 (`9aac43d`)

- `impeccable:impeccable` `polish`를 한 번 돌렸다(Operate 모드, 웹 전용 단계 제외, PRODUCT.md·DESIGN.md는 만들지 않음).
- 고친 것: 화면마다 `canvasNavigationBar()`(스택 바깥에 건 바탕은 행 비침을 못 막는다), 비활성 글자 버튼은 투명도 대신 `textMuted`, 카드 안 `Toggle` iOS 2pt 안으로.
- 남긴 것: 설정 화면 탭 바 뒤 비침, 하위 목록의 평평한 행, 설정 캡션 들여쓰기 24, `PhoneRoot.canvasBars()`의 중복 두 줄.
- 검증: 맥 테스트 287개 통과, iOS 빌드 성공. 맥 화면은 눈으로 확인하지 못했다.

### 추가 요청: 바로 추가와 위젯 (2026-12-01, 사용자가 이 세션에 직접 요청)

- 달력 링이 왼쪽으로 쏠려 보이는 것: 좌표는 가운데다(±1px). 트랙이 바탕 위 1.5:1이라 밝은 반쪽 호만 보이는 착시. 사용자 결정은 **그대로 둔다**.
- 바로 추가(`02b94d5`): 섹션 머리글 + 로 그 카테고리 아래에 입력 줄(`SectionAddRow`), 아래 입력창 왼쪽 칩(`CategoryChip`, 기본 미분류, 선택은 앱이 살아 있는 동안 유지). `thinktodo://add`(`AppDeepLink`)는 오늘 탭 + 입력창 포커스.
- 위젯(`b7aaead`): kind `TodayWidget` 하나에 네 크기. 소형 = 큰 링 + 남은 개수(목록·체크 없음), 중형 = 왼쪽 링 + 오른쪽 목록(체크 유지, 넘치면 마지막 줄을 아래로 흐리게, "외 n개"는 접근성으로만), 잠금화면 원형(링 + 남은 개수)·가로형(남은 개수 + 할 일 추가)은 `widgetURL(thinktodo://add)`. 위젯 안 글자 입력은 불가라 "누름 → 앱 입력창"으로 간다.
- 대형(4x4) 위젯은 만들지 않았다. 사용자 결정: 2단계(브리핑 데이터)가 생긴 뒤.
- `DayProgressRing`은 `Components/DayProgressRing.swift`로 떼어 위젯 타깃과 같이 쓴다(`project.yml` 위젯 sources).
- `opus-reviewer` 1회: 반드시 고칠 것 없음. 고친 것: 섹션 입력 줄은 적은 글자가 있으면 포커스를 잃어도 닫지 않음, 날짜가 바뀌면 입력 줄 닫음, 딥링크 포커스는 화면이 활성이 된 뒤에 줌, 맥의 입력 줄 포커스는 100ms 뒤, 잠금화면 plus 아이콘 접근성 숨김.
- 남긴 것: 맥에서 칩(`Menu` + 직접 그린 레이블) 모양과 VoiceOver 열기는 확인 못 함, 중형 위젯 체크 터치 영역 28pt(전부터 같음), 넘치는 중형 위젯에서는 완료 줄이 안 보여 체크 취소는 앱에서만.
- 검증: 맥 테스트 310개 통과, iOS 빌드 성공. 맥 화면은 눈으로 확인하지 못했다.

## 방향 전환: 디자인 먼저 (2026-12-01)

- 사용자 평가: 위젯이 투박하고 여백이 어긋남, 글자가 너무 굵음, 입력 줄의 칩(얇고 둥긂)과 입력칸(네모나고 두꺼움)이 따로 놂.
- 결정: 시안을 먼저 보여 주고 고른 뒤 구현한다. 고르기 전에는 Swift를 고치지 않는다.
- 시안 캔버스: https://claude.ai/artifact/3npTDV2XqAyC2KwWSXosCr (홈 화면 조합, 소형, 중형, 잠금화면·빠른 메모, 입력창).
- 시안 공통: 글자 굵기 regular/medium, 링 굵기 지름의 약 7.5%, 안쪽 여백 16 통일, 카테고리 색 조각 막대.
- 추가 요청: 잠금화면에서 직접 입력, 오늘 할 일 2개 표시 + 입력. 제약: WidgetKit에는 글자 입력칸이 없고 잠금화면 크기는 원형·가로형·한 줄뿐. 대안으로 "누르면 키보드가 올라온 빠른 메모 창"과 홈 화면 4x2 "2개와 입력 줄"을 시안에 넣음. 선택 대기.
- 리뷰 수정(5dcbd4e) 시뮬레이터 확인 A~E 통과. 남은 것: 섹션 입력 줄은 빈 곳 탭·스크롤로 포커스가 풀리지 않음.

### 시안 승인 뒤 구현 (2026-12-01, `0b5163d`, `c031c55`)

- 승인 조합: 소형 A(링+남은 수), 중형 B(색 조각 막대+2줄+메모 캡슐), 잠금화면 가로형 A(2줄+메모 줄), 원형(남은 수), 입력창 A(한 캡슐), `thinktodo://add` → 빠른 메모 시트. 중형 체크 원은 사용자 요청으로 16pt.
- 중형 세로 배치는 `TodayMediumMetrics`가 정한다: 줄 높이 24~28, 남는 높이는 세 틈에 정수로 고르게. SE 안쪽 높이 실측 114 → 줄 24, 틈 2/2/2. 17 Pro 약 132 → 줄 28, 틈 6/5/5.
- 색 조각 막대는 12개까지 조각, 그 이상은 비율 막대 하나(`TodaySegments.maxPieces`).
- 빠른 메모: return/보내기는 저장 후 포커스 유지. "완료"는 적던 글을 저장하고 닫는다. 글이 있거나 저장 중이면 끌어 닫기를 막는다. 저장 실패 시 시트와 글을 유지하고 시트 전용 알림 하나만 띄운다.
- 딥링크 요청(`addFocusPending`)은 `PhoneRoot`가 받자마자 끄고 토큰으로 시트에 넘긴다. 시트가 떠 있는 동안 `DayListView` 오류 알림은 미룬다(`defersErrorAlert`) — 밑에서 알림이 뜨려 하면 SwiftUI가 시트를 닫아 글을 잃던 문제.
- 위젯 타깃 sources에서 `DayProgressRing.swift`, `RingGradient.swift` 제거.
- 검증: 맥 테스트 322개/23 스위트 통과, iOS 빌드 성공(직접 재실행). 시뮬레이터 확인은 서브에이전트가 SE·17 Pro에서 수행.
- 주의: `CODE_SIGNING_ALLOWED=NO` 빌드를 시뮬레이터에 설치하면 앱 그룹이 사라져 저장소가 비워진다. 설치는 서명 빌드만. (TT-Screens 데모 데이터가 한 번 비워져 `-seedDemo`로 복원함.)
- 남긴 것: 중형에서 마지막 할 일을 체크하면 안내 글로 바뀌어 위젯에서 되돌릴 수 없음(시안대로). 줄이 1개일 때 틈이 넓어짐. `TodayProgress.dayProgress`·`segments`는 테스트만 쓰는 죽은 코드. 실제 VoiceOver 읽기, iPad 시트 크기 미확인.

- 2026-12-01 사용자 요청: 링 안의 숫자가 위로 떠 보임 → `TodayRing` 숫자에 `.offset(y: diameter * 0.02)`(소형 78 지름에서 약 1.5pt). 글꼴 수치로는 이미 가운데라 눈 보정값이다. 실제 중형 위젯은 B안이라 링이 없어 앱에서는 소형만 해당. 시안 캔버스는 소형 A·중형 A/C·홈 조합에 1.5px/2px 반영(버전 11). 잠금화면 원형은 요청 범위 밖이라 그대로.

## 맥 화면 단계 (2026-12-01, 상위 세션 추가 과제)

- 범위: 맥 화면 전체를 iOS 컴포넌트·토큰 기준으로 맞추고, 맥에 필요한 컴포넌트를 같은 테마로 추가. 맥 밀도에 맞춘다.
- 이 단계에 한해 macOS 앱을 직접 띄워 확인해도 된다(상위 세션 전달). 조건: 실제 저장소와 겹치지 않는 별도 저장소로만 실행, 키체인·네트워크 버튼 누르지 않음, 확인 뒤 종료.
- 커밋 메시지에 `Co-Authored-By` 없음.

### 맥 현황 조사 (2026-12-01)

- 번들 ID가 Debug/Release 같다. 인자 없이 띄우면 실제 저장소·UserDefaults·키체인에 닿고 서버 설정이 있으면 바로 동기화한다. `-gallery`만으로도 앱 환경이 만들어진다.
- `-ThinkTodoInMemory`는 저장소·키만 메모리이고 UserDefaults·알림 센터·네트워크는 실제 것을 쓴다 → 맥 확인용 격리 인자를 따로 둔다.
- 맥에 그대로 쓰이는 iOS 크기: 행 56, 체크 히트 44, 섹션 머리 44, 빠른 추가칸 48, 버튼 54/44/36, 사이드바 행 44, 달력 칸 54 고정·링 최대 40, 설정 버튼 54 높이.
- 앱 전체에 `onHover`, 포커스 표시, `keyboardShortcut`, `.commands`, 툴바 항목이 없다. `.help`는 `IconButton`뿐.
- 구조: `MacRoot.swift` `NavigationSplitView`(최소 1000×600, 사이드바 120–220), 오늘·달력은 `.inspector`(280–420), `CalendarScreen` 월 보기(≥320)+그날 목록(≥280).
- 격리 실행 인자 `-ThinkTodoIsolated`(`AppEnvironment.Mode.isolated`): 메모리 저장소·메모리 키·버리는 설정 묶음·가짜 알림 센터·나가지 않는 전송. 저장된 서버 주소를 읽지 않는다. 이 모드에서는 `-seedDemo`가 실제 설정의 서버 주소와 무관하게 데모 데이터를 넣는다(서버에 닿을 길이 없음). 맥 앱은 이 인자로만 띄운다. 맥 테스트 323개 통과.
- 남는 것: 창 위치 같은 AppKit 자체 상태는 실제 설정 영역에 저장될 수 있다(사용자 데이터 아님).

### 맥 구현·확인 결과 (2026-12-01)

- 커밋: `2ae0eb1` 격리 실행 인자, `39a73ad` 포인터 밀도·호버·상세 칸 머리, `c56ac50` 달력 상세 칸 넘침, `8d1fde5` 리뷰 수정.
- `DesignTokens.Density`: touch 54/44/36/48/44/56/26(그대로), pointer 36/30/26/36/30/40/20, iconGlyph 16/13, rowInset 8/5. `Size`는 `Density.current`를 읽는다. 포인터 최소 클릭 영역은 30(테스트로 고정).
- 새 컴포넌트: `PointerHover.swift`(행·버튼 호버 면), `InspectorHeader.swift`(상세 칸 머리: 제목 + 닫기), `QuickAddField` 맥 포커스 테두리(brandBright 1.5pt, 시스템 링 끔), 갤러리 "맥 포인터" 섹션.
- 달력: `CalendarScreen`의 달력 320·목록 280 최소 너비를 없앴다. 있으면 분할 뷰가 가운데 칸을 767 아래로 못 줄여 상세 칸의 닫기·삭제가 창 밖으로 잘렸다(창 1169에서 실측). 좁아지는 한계는 창 최소 1000이 막는다.
- 넓은 달력 칸(49–50pt)에서 링·숫자·`완료/전체`는 가운데다(실제 앱 확인).
- 글자 버튼 예외(시스템이 글자를 요구): 설정 "저장/연결 확인/키 지우기/지금 동기화", 시트 "취소/저장"·"취소/옮기기", 컨텍스트 메뉴 "내일로"·"삭제", 알림·확인 대화상자, 피커 레이블.
- 실제 앱(격리 모드)에서 본 것: 오늘, 오늘+상세 칸, 달력, 달력+상세 칸, 카테고리, 루틴, 루틴·카테고리 편집 시트, 설정(모양만, 버튼 안 누름), 갤러리. 스크린샷 `design-gallery/applied/mac/` 11장.
- 못 본 것: 포인터 호버(백그라운드 조작으로 못 만듦), 빈 상태, 창 최소 크기(1000)의 달력+상세 칸, 사이드바 220·상세 420, 오늘 입력칸의 포커스 테두리 켜짐/꺼짐, 체크 뒤 호버 면이 다른 행에 남는지, 큰 글자.
- 리뷰(`opus-reviewer` 1회): 중요 문제 없음. 고친 것 — MacRoot 낡은 주석, `QuickAddField` 빈 자리 탭이 `focus` 없을 때 포커스 안 줌, QuickMemoSheet 주석, 포인터 클릭 영역 테스트 기준 28→30. 안 고친 것 — 행이 옮겨질 때 호버 면 잔상 가능성, `MonthView` 칸 여백 2가 `CalendarDayCell`과 따로 적힘, QuickMemoSheet의 16·2 글자값, `NavigationAccent`의 `iconGlyph + 8`, 호버·포커스 테두리 동작 테스트 없음.
- 검증(`8d1fde5`): 맥 테스트 331개 통과, iOS 빌드 성공.

### iOS 수정 요구 (2026-12-01, 사용자 직접 요청)

- 빠른 메모는 하나를 추가하면 닫힌다(`8fdfed3`). 보내기·return·"완료" 모두 저장 뒤 닫는다. 테스트·빌드로만 확인했고 시뮬레이터 화면은 다시 보지 않았다. `QuickAddField` 빈 자리 탭 포커스(`8d1fde5`)도 같다.
- 잠금화면 위젯 4x2·3x2: 시스템에 없다. 잠금화면 위젯 종류는 `accessoryCircular`·`accessoryRectangular`·`accessoryInline` 셋뿐이고 자유 배치도 없다(iOS 26 기준). 대안은 사용자 결정 대기: 가로형 2개를 나란히 놓고 위젯 설정으로 항목 범위 고르기 / Live Activity / 그대로.
- 빠른 메모와 할 일 추가 합치기: 사용자 결정 대기. 권고는 시트를 없애고 위젯·딥링크가 오늘 화면 입력 줄에 포커스를 주는 방식(맥과 같음).
