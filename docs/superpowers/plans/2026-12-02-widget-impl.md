# 위젯 구현 계획 (맥·iOS)

- 날짜: 2026-12-02
- 브랜치: `claude/widget-impl-20a497` (병합·push 안 함)
- 정본 설계: `docs/superpowers/specs/2026-12-02-widget-design.md`
- 이 파일은 계획이자 장부다. 확인한 사실과 진행 기록을 아래에 계속 적는다.

## 1. 확인한 사실

### 1.1 코드 (2026-12-02 읽음)

- 위젯 타깃 `ThinkTodoWidget`은 iOS 전용, 앱에 `platformFilter: iOS`로 임베드. `StaticConfiguration`, kind `TodayWidget`.
- 순수 계산은 `ThinkTodoWidget/TodayEntry.swift`에 있고 테스트 타깃이 이 파일을 함께 컴파일한다(`ThinkTodoTests/TodayWidgetLogicTests.swift`).
- `SharedStoreLocation`: 그룹 ID `group.com.thinkmuk.thinktodo` 고정. 맥은 서명된 entitlement에 그 ID가 있을 때만 그룹 폴더, 아니면 `Application Support/ThinkTodo`.
- 맥 앱 entitlements에는 앱 그룹이 없다. 그래서 지금 맥은 항상 대체 경로다.
- `AppEnvironment`는 XCTest 아래에서 `.test` 모드(메모리 저장소, 버리는 defaults)다. 맥 테스트가 앱을 TEST_HOST로 띄워도 실제 저장소를 열지 않는다.
- 앱이 `UserDefaults`에 두는 키: 서버 주소(`serverURL`), 아침 알림(켬·시·분), 매일메일 트랙, 맥 곁 칸 선택. 저장소와 함께 옮겨야 한다.
- 딥링크는 `thinktodo://add` 하나. `RootView.onOpenURL`이 `addRequest`를 켠다. 날짜 고르기는 `AppScreens.pick(_:)`.
- 서명: `project.yml` 전역이 `CODE_SIGN_STYLE: Manual`, `CODE_SIGN_IDENTITY: "-"`, `DEVELOPMENT_TEAM: ""`. 검증 명령이 매번 `xcodegen generate`를 돌리므로 Xcode 화면에서 고른 팀은 다시 만들 때 지워진다.

### 1.2 문서 조사 (미확인 3항목)

| 항목                         | 확인한 것                                                                                                                                                                               | 출처                                                                                                          | 남은 미확인                                                                                                                            |
| ---------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| 무료 개인 팀에서 앱 그룹     | Apple 기능 표의 "App groups" 줄이 맥(ADP / Developer ID / Apple Developer)과 iOS(ADP / ADEP / Apple Developer) 모두 세 칸 다 "yes". "Apple Developer"는 무료 계정 칸이다.               | developer.apple.com/help/account/reference/supported-capabilities-macos, …-ios (원문 HTML의 `alt="yes"` 확인) | 표에 있다는 것까지만. 실제 무료 팀으로 서명해 보지 않았다.                                                                             |
| 맥의 그룹 ID 꼴              | `group.`으로 시작하면 프로비저닝 프로파일에 그룹이 들어 있어야 한다. `<팀 ID>.`으로 시작하면 프로파일이 필요 없고, 시스템이 접두사가 서명 팀과 같은지 본다. 팀 ID 꼴은 iOS에서 못 쓴다. | developer.apple.com/documentation/xcode/accessing-app-group-containers                                        | 권한이 없을 때 무슨 일이 나는지(창·실패)는 문서에 없다.                                                                                |
| 맥 14의 `Button(intent:)`    | `Button.init(intent:label:)`는 iOS 17.0+, macOS 14.0+.                                                                                                                                  | developer.apple.com/documentation/swiftui/button/init(intent:label:)                                          | API가 있다는 것까지만. 맥 위젯에서 실제로 눌리는지는 돌려 보지 않았다. Sequoia에서 인텐트가 안 돌았다는 포럼 글(thread/767383)이 있다. |
| 맥 위젯 pt 크기              | Apple HIG 위젯 문서의 크기 표는 iOS·iPadOS·visionOS·watchOS만 있고 맥은 "No additional considerations for macOS"뿐이다. iPhone 393×852에서 대형은 338×354.                              | developer.apple.com/design/human-interface-guidelines/widgets                                                 | **미확인.** 맥 수치를 적은 Apple 문서를 못 찾았다.                                                                                     |
| 맥 위젯 확장의 샌드박스 요건 | 문서에 언급 없음.                                                                                                                                                                       | developer.apple.com/documentation/widgetkit/creating-a-widget-extension                                       | **미확인.** 샌드박스 키를 넣어 둔다(앱 확장의 통례).                                                                                   |

## 2. 정한 것

설계 10절의 결정 ①~⑨는 그대로 따른다. 설계가 2단계에 넘긴 것과 구현에서 생긴 것만 여기서 정한다.

1. **맥 그룹 ID는 `<팀 ID>.com.thinkmuk.thinktodo`.** 프로파일 없이도 되고(1.2), 팀이 없으면 접두사가 비어 자연히 무효가 된다. iOS는 `group.com.thinkmuk.thinktodo` 그대로.
2. **맥에서 그룹을 쓰는 조건: entitlement의 그룹 ID가 `<서명 팀 ID>.com.thinkmuk.thinktodo`와 같을 때만.** ad-hoc 서명(팀 없음)은 지금처럼 대체 경로를 쓴다. 판정은 (entitlement 목록, 팀 ID)를 받는 순수 함수로 두고 테스트한다.
3. **팀은 gitignore된 `app/Config/Local.xcconfig`에 둔다.** `project.yml`의 서명 값은 변수(`THINKTODO_TEAM` 등)로 바꾸고 기본값은 커밋되는 `app/Config/Signing.xcconfig`(팀 없음, ad-hoc)에 둔다. Xcode 화면에서만 고르면 `xcodegen generate` 때 지워지기 때문이다. 팀 ID는 저장소에 들어가지 않는다.
4. **위젯 타깃은 하나를 멀티플랫폼으로.** entitlements만 sdk별로 가른다(맥용은 샌드박스 + 팀 접두사 그룹). 안 되면 맥 타깃을 따로 둔다.
5. **이전은 앱만, 저장소를 열기 전에 한 번.** 조건: 그룹을 쓸 수 있고, 그룹 defaults에 이전 표식이 없고, 옛 저장소 파일이 있다. 저장소(`-wal`, `-shm`, 부속 폴더 포함)를 모두 복사한 뒤 defaults 키를 복사하고 표식을 남긴 다음 원본을 지운다. 중간에 실패하면 복사한 것을 지우고 던진다(앱은 시작 오류 화면). 그룹에 이미 저장소 파일이 있으면 덮지 않는다.
6. **맥 위젯은 저장소를 만들지 않는다.** 그룹에 저장소 파일이 없으면 "앱을 먼저 여세요" 상태를 보인다(위젯이 빈 저장소를 먼저 만들어 이전을 막는 일을 없앤다).
7. **대형 줄 수는 실제 높이에서 계산한다.** 설계의 칸 높이로 계산하는 순수 함수이고, 안쪽 높이 326에서 6주 3줄 / 5주 4줄 / 4주 6줄이 나온다. 맥 크기가 미확인이라 고정 표를 쓰지 않는다.
8. **타임라인 항목: 지금, (고른 날이 있으면 만료 시각), 다음 자정.** 설계는 "항목 둘 유지"지만 1시간 뒤 오늘로 돌아오려면 그 시각의 항목이 있어야 한다. 고른 날이 없으면 둘 그대로다.
9. **고른 날 저장: `SharedStoreLocation.userDefaults`에 날짜 글자와 적은 시각.** 읽고 쓰는 쪽이 위젯뿐이라 그룹이 없어도 동작한다.
10. kind `TodayWidget`은 그대로 둔다(이미 올려 둔 위젯을 위해).

## 3. 단계

### A. 바탕 (서명 구성, 앱 그룹, 이전, 딥링크)

- `app/Config/Signing.xcconfig`, `.gitignore`에 `Local.xcconfig`, `project.yml` 서명 값 변수화
- `project.yml`: 위젯 타깃 멀티플랫폼, 맥 임베드, 맥 entitlements(앱·위젯)
- `SharedStoreLocation.swift`: 맥 그룹 ID 판정(테스트 먼저), 그룹 ID를 플랫폼별로
- 새 `LegacyStoreMigration.swift`(앱 타깃): 테스트 먼저(임시 폴더와 버리는 defaults로)
- `AppDeepLink.swift`에 `day(CalendarDate)`(테스트 먼저), `RootView`·`PhoneRoot`·`MacRoot` 처리
- `ThinkTodoApp.swift`: 맥에서도 위젯 다시 그리기
- 기존 위젯 코드가 맥에서 컴파일되게만 손본다(잠금화면 family 분기)

### B. 위젯

- 순수 계산(테스트 먼저): 달 격자, 대형 줄 수와 "+n개 더", 고른 날 만료, 타임라인 항목
- `WidgetStyle.swift`(스타일 + 설정 인텐트), `SelectDayIntent.swift`
- `TodayWidget.swift`: 설정 있는 구성, `systemLarge`, 항목에 이번 달 진행과 고른 날
- `TodayWidgetView.swift`: 대형, 중형 개편(막대·캡슐 제거), 소형(링 84, 전체 누름), 스타일 둘, 시스템 렌더링 모드
- 미리보기: 크기 × 스타일 × 상태

### C. 검증·리뷰

- 코어 테스트, 맥 테스트, iOS 시뮬레이터 빌드
- 맥 빌드 산출물에서 위젯이 빌드·임베드됐는지, `codesign -d --entitlements -`로 entitlement가 무엇으로 풀렸는지
- `Local.xcconfig`가 있을 때와 없을 때 `xcodebuild -showBuildSettings`
- `opus-reviewer` 전체 리뷰 한 번 → 수정 → Sonnet이 diff만 재리뷰

## 4. 이 세션에서 검증할 수 없는 것

팀 서명이 필요한 경로 전부: 맥 그룹 폴더 접근, 실제 자료 이전, 맥 위젯이 저장소를 읽는 것, 위젯 안 단추, 시스템 렌더링 모드의 실제 모습. 앱과 위젯을 실행하지 않으므로 화면도 눈으로 보지 않는다.

## 5. 진행 기록

- 2026-12-02: 설계 브랜치 병합, 코드 확인, 문서 조사, 계획 작성.
- 2026-12-02: 총괄 알림 — 사용자가 캔버스를 보고 "글·링 구역에 여백이 더 있어야 한다, 뭉쳐 있다"고 함. 설계 세션이 여백 값을 고치는 중. 그래서:
  - 위젯 뷰의 여백·치수 작업은 설계가 고쳐진 뒤로 미룬다. 총괄이 알리면 `git merge claude/widget-design-174670`을 다시 한다.
  - 여백과 무관한 일(A단계 전부, 순수 로직, `SelectDayIntent`, 스타일 설정, 설정 있는 구성, 타임라인)은 계속한다.
  - 여백·간격·칸 높이는 한곳(상수 묶음)에 모으고, 줄 수는 그 상수와 실제 높이에서 계산한다. 3/4/6줄을 확정값으로 굳히지 않는다(테스트도 "지금 상수에서 나오는 값"이 아니라 계산 규칙을 고정한다).
- 2026-12-02: 총괄 알림 — 여백이 고쳐짐. `claude/widget-design-174670`(`ac817c3`, `829dd14`)을 다시 병합했다. 정본은 설계 3.4절 "여백을 늘린 것" 표다.
  - 가장자리 여백 16, 할 일 한 줄 24, 주 한 줄 32, 소형 링 80. 글자 크기는 그대로.
  - 대형 줄 수는 안쪽 높이 322에서 6주 2줄 / 5주 3줄 / 4주 4줄(고정 몫 82 + 주 수 × 32, 한 줄 24). 2절 7번의 "326에서 3/4/6"은 이 값으로 바뀐다. 계산 방식(상수와 실제 높이에서 계산)은 그대로다.
  - 사용자가 여백을 또 고칠 수 있으므로 치수는 상수 묶음 한곳에 둔다.
- 2026-12-02: 총괄 알림 — 대형 달력 칸의 링 ↔ `완료/전체` 간격이 0 → 2로 넓어짐(`3e8ce90`). 다시 병합했다.
  - 주 한 줄은 32 그대로다(위 0.5, 링 20, 사이 2, 숫자 줄 9, 아래 0.5). 줄 수 2·3·4도 그대로다.
  - 이 간격도 치수 상수 묶음에 둔다.
- 2026-12-02: A단계(서명 구성, 앱 그룹, 이전, 딥링크)와 B단계(순수 계산, 위젯 화면, 스타일, `SelectDayIntent`, 타임라인) 구현 끝. 커밋 `7c2a235`~`ef59a14`, `f5945c6`~`1208946`.
- 2026-12-02: `opus-reviewer` 전체 리뷰 — 치명 0, 중요 1(이전이 중간에 끊기면 다시 시도하지 않음), 사소 5. 수정 커밋 `2bdad5b`, `e38add5`, `ebe556e`, `5ef84b9`, `07d6434`, `92ec71a`, `127cda2`. 고른 날 키가 위젯 인스턴스 공용인 것은 그대로 뒀다.
- 2026-12-02: Sonnet 재리뷰(diff 범위)와 총괄 결정으로 이전을 다시 고침(`65b7680`).
  - 설정 복사를 맨 앞으로 옮겼다. 그룹에 이미 있는 키는 덮지 않는다. 표식은 맨 마지막이라 어느 시점에 끊겨도 다음 실행이 이어받는다.
  - 그룹에 본 파일이 이미 있으면 저장소는 덮지 않고 표식만 적는다.
  - 옛 저장소 파일을 지우지 않는다(총괄 결정: 새 저장소가 열리는지 확인하기 전에 원본을 지우면 되돌릴 길이 없다).
- 2026-12-02: 마지막 트리(`65b7680`)에서 직접 돌린 값 — 코어 346개(31 스위트) 통과, 맥 830개(60 스위트) 통과, iOS 시뮬레이터 빌드 성공. 팀 서명이 필요한 것(4절)은 돌리지 못했다.
- 설계와 달라진 곳: 타임라인 항목 셋(지금, 고른 날 만료, 자정), + 단추 지름 22(3.1절 표를 따름), 체크 누름 영역은 줄 높이 24까지, 체크와 제목 사이 10, 반투명풍 테두리는 30%→14% 그라데이션, 순수 계산을 새 파일들로 나눔, 팀을 `Local.xcconfig`에 둠, 맥 그룹 ID는 팀 접두사 꼴.
