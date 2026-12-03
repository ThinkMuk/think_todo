# 1단계 ledger

세션이 바뀌면 계획(`2026-11-30-think-todo-stage1.md`), 계약(`docs/sync-contract.md`), 이 파일만 읽고 이어간다. 확정된 사실은 생기는 즉시 여기에 적는다.

## 현재 상태

- 2026-11-30: 사용자가 계획을 승인했다. P0 완료(저장소, xcodegen, 사전 조건 확인). 묶음 1 완료(HEAD `946a3fb`).
- 2026-11-30: **묶음 2 시작(앱 A1→A4 ∥ 이전 M2→M3). 기준 커밋 `946a3fb`. 묶음 3은 시작하지 않는다.**
- 2026-11-30: **묶음 2 끝(A1~A4, M2·M3, 두 줄 리뷰와 수정). 마지막 커밋은 `git log` 참고. 계약 문서 변경 없음. 묶음 3은 시작하지 않았다.**
- 2026-12-01: **묶음 3 끝(A6, A5, S4 구성, 두 줄 리뷰와 수정). 마지막 코드 커밋 `770bbbc`. 남은 것은 S4 실제 배포(사용자와 함께)와 그 뒤의 적재. 계약 문서 변경 없음. push 하지 않았다.**
- 2026-12-01: **호스팅을 정했다: Oracle Cloud Always Free, 오사카, VM.Standard.E2.1.Micro(1GB). VM 인스턴스는 만들었고 VM 안 설정과 첫 기동은 아직이다. 아래 '호스팅 결정과 VM 준비 (2026-12-01)'와 `thoughts.md` 31번 참고.**
- 2026-11-30: 묶음 1 시작. 기준 커밋 `518282e`. 세 줄(서버·코어·조사)을 동시에 돌린다.
- Ruling: subagent-driven-development 스킬의 기본값 대신 사용자 지시를 따른다 — `main`에서 그대로 작업(worktree·브랜치 없음), 리뷰는 작업마다가 아니라 묶음마다(서버 1회, 코어 1회), 서브에이전트는 커밋하지 않음, ledger는 이 파일 — 사용자 지시가 스킬보다 우선 — 틀리면 작업별 결함이 묶음 리뷰까지 늦게 잡힌다(총괄이 작업마다 테스트를 직접 돌려 보완).

## 사용자 결정 (2026-11-30)

- 실행 방식: 메인 세션(Fable)이 총괄, 서브에이전트에 분배. Orca는 쓰지 않는다.
- git: 커밋은 총괄만 한다. 서브에이전트는 커밋·브랜치 변경 금지.
- 배포: 1단계에서 클라우드 VM까지 간다(Oracle Cloud Always Free 1순위). 계정 생성과 VM 만들기는 사용자가 한다.
- Apple 개발자 계정: 무료(Personal Team). 실기기 빌드는 짧게 만료되므로 주기적으로 다시 설치한다. 데이터는 서버에 있으므로 재설치해도 복구된다.
- 설계에 대한 추가 수정 사항 없음("수정할 게 있어"는 해결됨).
- AI 활용·오케스트레이션 방식은 `ai-workflow.md`에, 제품 결정은 `thoughts.md`에 기록한다.

## 사용자 결정 (2026-11-30, 묶음 2 시작 전)

- **todo mate 이전은 단 한 번이다.** 전체 기록을 한 번에 받아 내 서버에 넣고 끝낸다. `app/`·`server/`에는 todo mate를 아는 코드를 넣지 않는다. 주기 실행·증분 동기화·예약 작업·토큰 저장/갱신 기능을 만들지 않는다. 스크립트는 `tools/todomate/`의 일회용 도구다. 재실행 멱등(결정적 id)은 중간 실패 뒤 다시 돌리기 위한 안전장치로만 둔다. 원본 덤프(`tools/todomate/raw/`, git 제외)는 로컬 백업으로 남긴다.
- todo mate 계정은 **구글 로그인**이다. 이메일·비밀번호 전제의 M2 설계는 폐기. 브라우저에서 얻은 토큰을 실행 시 한 번 입력받는다(파일·저장소·로그에 남기지 않음). 실행은 사용자가 한다. 총괄과 에이전트는 실계정으로 실행하지 않고 가짜 응답 픽스처로 테스트한다.
- 종료된 목표(`finishType`이 null 아님)는 일반 카테고리로 그대로 옮긴다.
- 동기화에서 빠진 레코드(`Outcome.pushRejected`, `unreadableRecordIDs()`)는 설정 화면의 동기화 항목에 표시한다(올리지 못한 변경 개수, 마지막 동기화 시각). 하루 화면에는 배너를 띄우지 않는다(A4).
- 앱 검증은 iPhone 시뮬레이터와 macOS 빌드까지. 실기기 설치와 무료 계정의 App Group·위젯 확인은 묶음 3 직전.

## Ruling (묶음 2, 상위 총괄 전달)

- Ruling: 앱은 `.unauthorized`를 받으면 항상 로그아웃 처리하고 로그인 화면으로 보낸다. 로컬 데이터는 지우지 않는다 — 계약 6장 5번, 코어가 재시도 401 뒤에도 토큰을 남기는 점(C5)을 앱이 닫는다 — 틀리면 일시적 401에 로그인이 풀린다(1인용이라 감수).
- Ruling: 이전에서 `routineID`는 옮기지 않고 `routineId = null`. 본인 Goal 목록에 없는 `goalID`는 `categoryId = null`. id는 `uuid5(계약 네임스페이스, "todomate:{원본 문서 id}")`. 제목은 trim 후 UTF-16 단위로 자르고 빈 제목은 `(제목 없음)`. 출력은 계약 1장 제약(NUL·짝 없는 서로게이트 금지, 연도 0001~9999, `sortOrder` 32비트, null 키 생략 금지)을 모두 만족 — 나쁜 레코드 하나가 push 전체를 400으로 막는다.
- Ruling: M1 문서 9장의 미확인 가정(`date`가 UTC 자정 epoch ms, 완료 필드 이름 등)은 M3 한곳에 모으고, 덤프가 가정과 다르면 변환하지 않고 멈춘다. 추출(M2)과 적재(M3)는 분리하고, 변환 미리 보기(건수·날짜 범위·표본) 확인 뒤 적재한다.
- Ruling(총괄): 덤프 형식 — `tools/todomate/raw/Goal.json`·`TodoItem.json`은 Firestore REST가 돌려준 `document` 객체(`name`, `fields`, `createTime`, `updateTime`)를 고치지 않고 담은 JSON 배열, `manifest.json`은 `{"complete": true, "collections": {"Goal": n, "TodoItem": m}, "uid": …, "extractedAt": …}`이며 맨 마지막에 쓴다. M3는 `complete`가 없거나 건수가 다르면 멈춘다 — 한 번뿐인 이전에서 부분 덤프가 조용히 적재되면 안 됨 — 틀리면 형식만 바꾸면 된다.
- Ruling(총괄): 이전 레코드의 시각은 전부 원본에서 유도한 결정적 값이다(`now()` 금지). 재실행마다 `updatedAt`이 새로워지면 다시 APPLIED되어, 이전 뒤 앱에서 고친 내용을 덮는다.
- Ruling(총괄): `project.yml`에 위젯 타깃은 넣지 않는다(A5는 묶음 3). App Group entitlement가 서명 없는 로컬 빌드·실행을 막으면 Application Support 대체 경로로 가고 미결에 적는다.
- Ruling(총괄, M2): 추출은 사용자가 데스크톱 Chrome에서 `https://www.todomate.net`에 구글로 로그인해 얻은 Firebase ID 토큰(약 60분) 하나를 실행 때 터미널에 붙여넣는 방식. `getpass`는 쓰지 않는다(1024자 이상에서 멈춤 — 조사에서 pty로 확인) → termios 비정규 읽기. API 키·App Check 헤더는 붙이지 않는다. `aud`·`iss`·`exp`(남은 수명 600초 이상) 검사 뒤 `Goal limit 1` 탐침, 본 추출은 `__name__` 정렬 + `limit 300` + `startAt(before:false)` 커서. 401·403은 즉시 멈춤, 이어받기 없음(다시 실행하면 처음부터), refresh token 교환 없음 — 토큰 저장·갱신 금지 제약과 한 번뿐이라는 전제 — 틀리면(App Check가 강제되면) 탐침이 403으로 멈추고 사용자에게 알린다. 조사 원문은 세션 scratchpad `m2-research.md`(저장소 밖).
- Ruling(총괄, A1): macOS 개발 빌드는 ad-hoc 서명이라 App Group entitlement를 뺀 `ThinkTodo-macOS.entitlements`를 쓰고 저장소는 Application Support 대체 경로. macOS 키체인은 레거시 키체인 그대로 둔다(파일 토큰으로 낮추지 않는다) — 보안을 총괄 판단으로 약하게 만들지 않음 — 틀리면 개발 빌드를 다시 만들 때마다 키체인 암호 창이 뜬다(개발 팀 서명이 생기면 사라질 것으로 추정, 미확인).

## 환경 (2026-11-30 확인)

- Xcode 26.4.1. 모든 Swift/Xcode 명령에 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` 필요.
- iOS 시뮬레이터: 처음 확인 때는 런타임이 없었으나, 사용자가 iOS 플랫폼을 설치했고 상위 총괄 세션이 확인했다(iOS 26.4 런타임, iPhone 17 Pro 등 사용 가능 — 상위 세션 전달, 이 세션에서 직접 확인하지는 않음).
- Docker 데몬 켜짐(서버 29.4.0), Compose v5.1.2.
- xcodegen 2.49.0 설치됨(`/opt/homebrew`).
- Java 21, mvn, python3 3.14, node 있음. gradle 없음.
- Spring Boot: start.spring.io 기본값 4.2.0 (S1에서 이 버전으로 시작. Java 21 지원).
- `~/.claude/hooks/deny-secret-reads.sh`가 명령에 `.env` 문자열이 들어간 Bash 호출을 막는다. `.env.example`류 파일은 Write 도구로 만들고, Bash 명령에는 그 문자열을 쓰지 않는다.
- 사용자가 설치했다는 플러그인(swift-lsp, Java Backend Skills, SwiftUI guidance for macOS, docker-skills)은 2026-11-30 세션의 스킬 목록에 보이지 않았음. 새 세션에서 보이면 작업 브리프에 넣는다.

## 미결

| 언제 필요         | 내용                                                                                                                                                                                                                                                                                                                                               | 상태 |
| ----------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---- |
| A1 전             | iOS 플랫폼(시뮬레이터) 설치 — 사용자                                                                                                                                                                                                                                                                                                               | 완료 |
| 묶음 3 직전       | 무료 계정에서 App Group·위젯 확장이 되는지 실기기 빌드로 확인(묶음 2는 시뮬레이터·macOS 빌드까지만)                                                                                                                                                                                                                                                | 대기 |
| 개발 팀 서명 뒤   | macOS 위젯과 macOS 앱 그룹(id 형식, 공유 저장소 경로). 묶음 3에서는 위젯을 iOS에만 넣었다. macOS는 개발 팀 서명이 있어야 앱 그룹을 쓸 수 있어 보류                                                                                                                                                                                                 | 보류 |
| S4 Step 4         | 구성 파일·스크립트·문서는 끝났다(`ead0b51`). 호스팅과 VM 인스턴스는 정해졌다(아래 '호스팅 결정과 VM 준비'). 남은 것: VM 안 설정, clone, `prod.env`, DDNS 도메인, 첫 기동·TLS 확인, 백업, Actions 배포 키·Secrets — 사용자와 함께. 배포 시점에 무료 조건 재확인                                                                                     | 대기 |
| M2                | 사용자가 실제 추출·변환을 끝냄(2026-11-30). Goal 8건, TodoItem 3923건 → 카테고리 8건, 할 일 3923건, 건너뜀 0. 날짜 2021-11-28 ~ 2027-09-30, 완료 3430 / 미완료 493. 루틴 출신 859건은 일반 할 일, 종료된 목표 1건은 일반 카테고리. 결과는 `tools/todomate/raw/`, `tools/todomate/out/`(git 제외)                                                   | 완료 |
| M2 실행 때        | App Check 403 없음, 콘솔의 `firebase_auth` 전역으로 토큰을 얻음(스니펫 A), 추출 13.7초 — 사용자 실행으로 확인                                                                                                                                                                                                                                      | 완료 |
| S4 뒤             | 적재(`load.py`): 운영 서버에 `--dry-run` 먼저, 그다음 실제 적재(3931건, 배치 8개). 로컬 개발 서버에는 넣지 않는다. 토큰은 더 필요 없다                                                                                                                                                                                                             | 대기 |
| 묶음 3 전         | 카테고리·루틴 편집 시트가 열 때의 사본을 통째로 저장하던 문제 — 코어 `update(from:to:)`(Category, Routine) 추가, 시트는 바뀐 칸만 저장. 총괄 재실행: 코어 231개, 앱 79개 통과, iOS 빌드 성공. 시트 화면 자체는 실행해 보지 않았다                                                                                                                  | 완료 |
| 묶음 3 전         | macOS 단일 `Window`에서 창을 닫으면 앱이 끝나는지, 키체인에 토큰이 실제로 남는지(시뮬레이터 확인은 메모리 토큰이었다) — macOS 앱을 실행하지 않아 미확인                                                                                                                                                                                            | 대기 |
| M3 실행 때        | 501건 이상의 다중 배치 적재 — 로컬 서버에 1113건(배치 3개) 2회 적재로 확인: 1회차 APPLIED 1100·IGNORED 13, 2회차 IGNORED 1113, 종료 코드 0                                                                                                                                                                                                         | 완료 |
| 묶음 3            | 서버 주소를 바꾸거나 로그아웃할 때 `lastPulledSeq`를 0으로 — `8a3d89b`, 틈 수정 `770bbbc`. 미전송 표시는 건드리지 않는다(아래 '운영 전환 전' 행)                                                                                                                                                                                                   | 완료 |
| macOS 앱 실행 때  | macOS 개발 빌드의 키체인 암호 창(ad-hoc 서명), App Group이 켜질 때 대체 경로 데이터 이동 — macOS 앱을 실행하지 않아 미확인                                                                                                                                                                                                                         | 대기 |
| 운영 전환 전      | 앱이 로컬 개발 서버에 이미 올린 레코드는 미전송 표시가 없어 빈 운영 서버에 다시 올라가지 않는다. 운영 주소로 바꾸기 전에 기기의 로컬 저장소를 비우는 절차(앱 삭제 후 재설치)를 정하고 `docs/deploy.md`에 적는다                                                                                                                                    | 문서 작성(`docs/deploy.md` 9장, 2026-12-03). 실제 비우기는 사용자가 전환 때 실행 |
| M2 적재 전        | 위젯이 타임라인을 만들 때마다 `fetchAll`로 전부 읽는다(`TodoService`는 화면 개편 쪽 파일이라 손대지 않음). 약 3,900건이 들어온 뒤 위젯 메모리를 재고, 넘치면 날짜 범위 조회를 코어에 추가                                                                                                                                                          | 대기 |
| S4 Step 4         | 운영 구성에서 로컬로 확인하지 못한 것(`docs/deploy.md` 11장): 실제 VM의 TLS 발급, Actions 실행, SSH `restrict,command=`, rclone 원격, ping 서비스, Linux에서 Caddy가 보는 클라이언트 IP, 1GB VM에서 `--build`                                                                                                                                      | 대기 |
| 원인 미상         | 코어 `swift test`가 가끔 SIGSEGV로 죽는다(40회 중 3~4회, 묶음 3 변경 전 커밋에서도 재현, 예: `mergeRemoteKeepsNewerLocalPending(kind: swiftData)`). 다시 돌리면 통과한다. 원인을 찾지 못했다                                                                                                                                                       | 대기 |
| 발생하면          | 로컬에서 깨진 레코드가 서버에도 있으면 전체 다시 받기가 `corruptRecord`에서 멈춘다(받은 위치 0 초기화 뒤에도 같다). 결정 16·19 범위 밖의 조합. 수단은 만들지 않았다                                                                                                                                                                                | 대기 |
| 화면 개편 병합 때 | 화면 개편(결정 24)은 별도 브랜치. 묶음 3은 `Views/*`, `Day/*`, `Calendar/*`, `DesignTokens.swift`, `TodoService.swift`와 그 테스트, `SyncScheduler`의 `reloadScreensOnFinishedRuns`·`forEachFinishedRun`을 건드리지 않았다. `AppEnvironment.swift`, `SettingsViewModel.swift`, `SyncScheduler.swift`(다른 줄)는 양쪽이 고쳤을 수 있어 병합 때 확인 | 대기 |

## 작업 상태

| 작업        | 상태      | 메모                                                                                                                                                                                          |
| ----------- | --------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| P0          | 완료      | 첫 커밋. `.xcodeproj`는 생성물이라 git에서 제외                                                                                                                                               |
| S1          | 완료      | `974b9f9`. 총괄 재실행 11개 통과(스킵 0)                                                                                                                                                      |
| S2          | 완료      | `ad742db`. 총괄 재실행 38개 통과(스킵 0)                                                                                                                                                      |
| S3          | 완료      | `444ae2a`. 묶음 리뷰 완료, 수정 `6df4379`. 총괄 재실행 342개 통과(스킵 0)                                                                                                                     |
| C1          | 완료      | `468c244`. 총괄 재실행 32개 통과. Persistence 타깃은 빈 타깃이 빌드를 깨서 C3에서 추가                                                                                                        |
| C2          | 완료      | `c863e59`. 총괄 재실행 61개 통과                                                                                                                                                              |
| C3          | 완료      | `138bba0`. 총괄 재실행 129개 통과(10개 스위트, 경고 0)                                                                                                                                        |
| C4          | 완료      | `c0fef22`. 총괄 재실행 157개 통과(경고 0)                                                                                                                                                     |
| C5          | 완료      | `47b09c8`. 묶음 리뷰 완료, 수정 `c004d19`. 총괄 재실행 204개 통과(경고 0)                                                                                                                     |
| M1          | 완료      | `ce3e958`. `docs/todomate-firestore.md`. 미확인 항목은 문서 9장                                                                                                                               |
| A1          | 완료      | `c260dc4`. 총괄 재실행: xcodegen, macOS·iOS 시뮬레이터 빌드 성공, 앱 테스트 1개 통과                                                                                                          |
| A2          | 완료      | `79db9f0`. 총괄 재실행: 빌드 2종 성공, 앱 테스트 12개 통과                                                                                                                                    |
| A3          | 완료      | `b213622`. 달력, 미루기, 카테고리·루틴 관리 화면                                                                                                                                              |
| A4          | 완료      | `ee7b70d`. 묶음 리뷰 완료, 수정 `58cbc88`. 총괄 재실행: 코어 215개, 앱 72개 통과, iOS 시뮬레이터·macOS 빌드 성공. 시뮬레이터에서 로컬 서버 상대로 로그인→추가·완료→자동 동기화 확인(에이전트) |
| M2          | 완료      | `d6acf58`. 묶음 리뷰 완료, 수정 `cc857b5`. 총괄 재실행: 이전 도구 테스트 157개 통과(python 3.14, 3.9). 실제 추출은 사용자 몫                                                                  |
| M3          | 완료      | `dcf9e75`, `5eeda43`, 리뷰 수정 `cc857b5`. 로컬 서버 2회 적재: 1회차 APPLIED 13, 2회차 IGNORED 13(`rejected` 대조로 내용 일치 확인), 종료 코드 0                                              |
| A6          | 완료      | `0ab75a1`. 아침 알림. 기본 꺼짐, 켤 때 권한 요청, 7일치 로컬 알림을 데이터가 바뀔 때마다 다시 예약. iPhone 17 시뮬레이터에서 예약한 시각에 알림이 도착하는 것 확인                            |
| A5          | 완료      | `e8ca90d`. 오늘 할 일 위젯(iOS만). 리뷰 수정 `770bbbc`. iPhone 17 시뮬레이터에서 위젯 추가·표시·체크·앱 반영 확인. 리뷰 수정 뒤 빌드(`770bbbc`)로도 날짜가 넘어간 뒤 새 할 일을 위젯에서 체크해 앱에 반영되는 것을 다시 확인(2026-12-01)                                                     |
| S4          | 구성 완료 | `ead0b51`. 운영 compose, Caddy, 백업·복원·배포 스크립트, Actions 워크플로, `docs/deploy.md`. 총괄 재실행: `bash -n` 3개, compose config, YAML 파싱 통과. 실제 배포(Step 4)는 대기             |
| 묶음 3 리뷰 | 완료      | 서버 줄·앱 줄 Opus 리뷰 1회씩, 수정 재확인은 Sonnet. 받은 위치 초기화 `8a3d89b`, 앱 줄 수정 `770bbbc`. 총괄 재실행: 코어 242개, 앱 147개 통과, iPhone 17 시뮬레이터 빌드 성공                 |

## 확인한 사실 (묶음 1)

- C1: 디코드는 시각·달력 날짜 형식만 엄격히 보고(24자 `…SSSZ`만), weekdays·color·길이·isDone/doneAt 불변식은 거절하지 않는다(pull 한 건 실패가 동기화 전체를 멈추지 않게). 따라서 **레코드를 만드는 쪽(TodoService, 화면)에서 계약 제약을 지켜야 한다** — 어기면 서버가 push 묶음 전체를 400으로 거절해 계속 막힌다. 코어 리뷰에서 확인할 것.
- C1: `mergeDecision`은 `updatedAt`을 밀리초로 잘라 비교한다. 선택 필드는 인코드 시 항상 `null` 키, 디코드 시 키 누락 허용.
- M1: todo mate는 Firebase 프로젝트 `mate-914f3`, 최상위 컬렉션 `Goal`(`userID`)·`TodoItem`(`writerID`), Firestore REST `:runQuery`. 완료 필드 이름이 선례끼리 다르다(`isDone` 대 `completed`). `date`는 UTC 자정 epoch ms로 읽힘(틀리면 하루씩 밀림) — M2 첫 실행의 원본 덤프로 확인해야 한다. 사용자 계정이 이메일·비밀번호 로그인인지 M2 전에 사용자에게 물어야 한다.
- C2: 정렬은 어디서나 `sortOrder` → `createdAt` → `id` 3단 키(기기끼리 순서가 같게). 그날 할 일이 없는 카테고리는 그룹을 만들지 않는다(A2에서 빈 그룹이 필요하면 바꾼다). 목록에 없는 `categoryId`도 미분류로 간다.
- C2: **`Category`가 Foundation(ObjC)의 `Category`와 이름이 겹친다.** 패키지 밖(테스트, 앱)에서는 `ThinkTodoCore.Category`로 써야 한다. 모델 이름은 계획대로 두고, 앱(A1)에서 한 곳에 typealias를 두는 것으로 처리한다.
- M1: 문서에 Firebase 웹 API 키 값은 옮기지 않았다(공개 설정값이지만 시크릿 스캐너에 걸릴 수 있어 출처 위치만 남김).
- S1: 실제 좌표 — Spring Boot 4.2.0, 스타터 `spring-boot-starter-webmvc`/`-jdbc`/`-flyway`, Flyway 12.11.0(`flyway-database-postgresql`), Jackson 3(`tools.jackson`), Testcontainers 2.0.5, JUnit 6, 테스트 클라이언트 `RestTestClient`(`@AutoConfigureRestTestClient`).
- S1: `./mvnw -q test`는 성공해도 `BUILD SUCCESS`를 찍지 않는다(계획 문구와 다름). 성공 신호는 종료 코드 0과 `target/surefire-reports`의 tests/skipped/failures.
- S1: 이 Mac의 5432 포트는 로컬 PostgreSQL 16이 쓰고 있다. `compose.yaml`의 `db`는 호스트 포트를 열지 않는다. compose 프로젝트 이름은 `think-todo`(다른 프로젝트 `server`와 충돌 방지).
- S1: `compose.yaml`은 `APP_USERNAME`, `APP_PASSWORD_HASH`, `JWT_SECRET`을 필수(`:?`)로 둔다. `up`뿐 아니라 `down`·`logs`도 값이 없으면 멈춘다. bcrypt 해시는 작은따옴표로 감싸야 `$`가 보간되지 않는다. 개발용 볼륨 `think-todo_db-data`가 남아 있다(DB 비밀번호를 바꾸면 볼륨을 지워야 함).
- S1: `server_seq` 컬럼에 기본값이 없다(S3가 `nextval('server_seq')`를 직접 부른다). 테스트 정리는 TRUNCATE만 하고 시퀀스를 되돌리지 않으므로 테스트는 `serverSeq`가 1부터라고 가정하면 안 된다.
- Ruling: 응답 Content-Type은 `application/json`이면 계약 5장을 만족한 것으로 본다(charset 파라미터를 강제하지 않음) — JSON은 UTF-8이 기본이고 Swift·Python 클라이언트 모두 UTF-8로 읽는다 — 틀리면 서버에 헤더 설정 한 줄을 추가한다.
- S2: Spring Security 7.2(`spring-boot-starter-security-oauth2-resource-server`, nimbus)로 Bearer 검증. `Clock` 빈은 `common/ClockConfig`, 테스트는 `MutableClock`으로 시간을 옮긴다. 테스트용 액세스 토큰은 `IntegrationTestBase.accessToken()`.
- S2: 계획 밖 판단(서버 리뷰에서 확인할 것) — 만료 허용 오차(skew) 0초, `/auth/**`는 Authorization 헤더를 보지 않음, ERROR 디스패치 permitAll, 만료된 리프레시 행 정리.
- S2: 훅 때문에 서브에이전트가 `server/` 환경 변수 예시 파일을 읽지도 못했다. 예시 파일에 해시 작은따옴표 안내와 `JWT_SECRET` 32바이트 이상 안내가 있는지는 **미확인**(사용자 확인 필요).
- C3: `ThinkTodoPersistence` 타깃 추가. `SwiftDataStore.init(url:) throws`(계획에는 throws 없음), `url == nil`이면 메모리 저장소, `ModelActor` 하나로 직렬화. 계약 테스트(`LocalStoreContractTests`)는 `InMemoryStore`와 `SwiftDataStore` 양쪽에 같은 케이스를 돌린다.
- C3: 계획 밖 판단(코어 리뷰에서 확인할 것) — `saveLocal`이 삭제된 레코드를 되살리지 않고 `updatedAt`을 `max(들어온 값, 저장된 값+1ms)`로 올림, 제목 길이는 trim 후 `utf16.count`, `pending(limit:)` 순서는 `updatedAt`→종류→`id`, `TodoService` 쓰기는 `AsyncGate`로 직렬화, 읽기는 전부 `fetchAll()`.
- C4: `APIError`는 `Sync/SyncAPI.swift`에 이미 있다(C5에서 다시 선언하지 않는다). `SyncEngine`은 `.unauthorized` 외 모든 오류를 `.offline`으로 돌려준다. 실행 중 `syncNow`는 진행 중인 실행에 합류한다(그 뒤 생긴 변경은 다음 동기화 몫 → C6 스케줄러가 추가 동기화를 예약해야 함).
- C4: 코어 리뷰에서 확인할 것 — (a) pull 병합과 `lastPulledSeq` 저장이 원자적이지 않다(병합 멱등에 기댐), (b) 형식이 틀린 미전송 레코드가 있으면 push가 400→`.offline`으로 영원히 막힌다, (c) `concurrentSyncNowRunsOnce`가 300ms sleep에 의존, (d) FakeServer가 병합 표를 직접 구현(계약 4·5장과 대조).
- S3: 요청 본문은 Jackson 자동 바인딩이 아니라 `JsonNode`로 직접 파싱·검증한다(`PushRequestParser`, `SyncFormats`). 문자열 길이는 UTF-16 단위(앱 `TodoService`와 같음), nullable 키가 빠지면 400, 모르는 키는 무시. pull의 `limit` > 1000은 1000으로 줄이고, `since < 0`·`limit < 1`·숫자 아님은 400. push 응답 `serverSeq`는 네 테이블 `server_seq` 최댓값.
- S3: `AuthControllerTest`의 보호 경로를 `/api/v1/unmapped`로 바꿨다(pull 컨트롤러가 생겨서).
- C5: `AuthClient`의 `baseURL`은 서버 원점(`https://host`)이고 `/api/v1`은 클라이언트가 붙인다(A1에서 `/api/v1`까지 넣으면 경로가 겹친다). `URLSessionTransport`가 공개로 들어 있다(테스트 없음). 선제 리프레시 없음(`accessExpiresAt` 미사용), `logout`은 로컬 토큰만 지운다.
- C5: 코어 리뷰에서 확인할 것 — 리프레시 성공 후 재시도가 또 401이면 `.unauthorized`를 던지되 토큰은 유지(`isLoggedIn`이 true로 남음), 리프레시가 5xx·전송 실패면 토큰 유지, `sessionEpoch`(리프레시 중 로그아웃·재로그인 결과 버림)에 테스트 없음.

## 체크포인트: 묶음 1 리뷰 단계 (컴팩션 후 복구용)

- HEAD `47b09c8`(C5). 구현 S1~S3, C1~C5, M1 모두 커밋됨. 서버 287개, 코어 180개 통과.
- 서버 리뷰 완료: Critical 0 / Important 4 / Minor 16. 리뷰 문서는 세션 scratchpad의 `server-review.md`, 코어는 `core-review.md`(작성 중).
- 서버 수정 진행 중(`sonnet-coder`, `server/`만): I2 pull 격리 수준 고정 테스트, M1 push `READ_COMMITTED` 명시, M3 포트 `127.0.0.1` 바인딩, M7 짝 없는 서로게이트 거절, M8 연도 0000 거절, M9 미사용 test 스타터 제거, M11 동시 refresh 테스트.
- 계약 문서 명확화(총괄이 직접, 미커밋): 길이 단위 UTF-16, NUL·짝 없는 서로게이트 금지, 연도 0001~9999, results 순서, null 키 생략은 형식 오류, refresh 유예 없음, pull 파라미터 범위.
- Ruling: I1(로그인 시도 제한)은 S4(Caddy `rate_limit` 또는 서버 카운터)로 미룬다 — 서버가 아직 공개되지 않았고 묶음 1 범위 밖 — 공개 배포 전에 빠지면 무차별 대입에 노출.
- Ruling: K1(레코드 하나의 400이 동기화 전체를 멈춤)은 계약 구조를 바꾸지 않고 클라이언트 검증을 서버와 맞추는 것(NUL·서로게이트 거절)으로 막는다 — 계약 구조 변경은 상위 세션 승인 사안 — 검증이 어긋나는 새 경우가 생기면 다시 멈춘다. 남은 문제로 보고.
- Ruling: K2(서버 DB 복원 시 since 역전), M2(재사용 탐지), M5(요청 크기 상한), M10(Dockerfile), M12(서버 `DeterministicIds` 미사용)는 고치지 않고 남은 문제로 보고 — S4 배포 구성에서 다룰 성격.
- 남은 순서: 서버 수정 재실행·diff 재확인·커밋 → 코어 리뷰 지적 수정(클라이언트 NUL·서로게이트 검증 포함)·재확인·커밋 → `ai-workflow.md` 03·04, `thoughts.md` 15번~ → 최종 재실행·보고. 묶음 2는 시작하지 않는다.
- 서버 리뷰 수정 완료: I2, M1, M3, M7, M8, M9, M11. 서버 342개 통과(총괄 재실행). diff 재확인(`sonnet-coder`) 결과 Critical·Important 0, 계약 문구 1건(길이의 공백 처리)만 고침.
- 서버 수정 커밋 `6df4379`. 코어 리뷰 완료: Critical 0 / Important 2 / Minor 12 (scratchpad `core-review.md`).
- Ruling: 계약 6장에 7·8번(기기 사전 검증, push 400이면 pull 계속·결과로 드러냄)을 추가한다 — 리뷰 I2가 계약에 400 때 기기 동작이 없다고 짚음, API·병합 규칙은 그대로라 서버 영향 없음 — 틀리면 엔진 결과 타입을 다시 고친다.
- Ruling: 코어 수정 범위는 I1(연도 범위 검증 + 손상 레코드 하나가 저장소 전체를 막지 않게), I2-1·2(NUL·Int32·연도 검증, 400 구분), M7, M8, M9(a), M10. 나쁜 레코드 배치 격리, 이미 저장된 나쁜 tombstone 정규화, M1(같은 ms 동률), M2(서비스·엔진 경합), M3·M4(401 뒤 앱 처리), M5, M6, M11, M12는 고치지 않고 남은 문제로 보고.
- 코어 리뷰 수정 완료: I1, I2-1·2, M7, M8, M9(a), M10. 코어 204개 통과(총괄 재실행). diff 재확인 결과 Critical·Important 0, Minor 4(주입 시계 미검증, accept 검증 순서, refresh 400이 `.pushRejected`로 분류, 손상 레코드와 같은 id의 원격 레코드가 오면 pull 정지) — 고치지 않고 남은 문제로 보고. 계약 1장 sortOrder를 "32비트 정수"로 명시.
- 추가된 public: `CalendarDate.isInContractRange`, `TodoServiceError`의 `invalidMemo`·`invalidSortOrder`·`invalidDate`·`invalidTimestamp`, `SyncEngine.Outcome.pushRejected`, `SwiftDataStore.unreadableRecordIDs()`.
- `ai-workflow.md` 03·04, `thoughts.md` 15·16 작성. 묶음 1 종료. 묶음 2는 시작하지 않음.

## 확인한 사실 (묶음 2)

- 앱 줄 리뷰(Opus 1회): Critical 1(상세 화면이 낡은 사본을 통째로 저장), Important 3(서버 주소 변경 시 옛 토큰, 로그아웃 도중의 401 처리, macOS 창마다 스케줄러). 모두 `58cbc88`에서 수정. diff 재확인(Sonnet) 결과 Critical·Important 0.
- 이전 줄 리뷰(Opus 1회): Critical 0, Important 3(서로게이트 raw 쓰기, `rejected` 무시, 실서버 연결 테스트 없음). 모두 `cc857b5`에서 수정.
- 코어에 `TodoService.update(from:to:) -> Bool` 추가: 바뀐 제목·메모·카테고리만 새로 읽은 레코드에 적용. 앞뒤 공백만 다른 제목은 바뀐 것으로 치지 않는다.
- `SyncScheduler`는 앱에 하나(`RootView`에 주입). 엔진이 돈 실행이 끝나면 하루·달력·관리 화면을 다시 읽는다. 세션 세대 번호로 낡은 401을 무시한다.
- `load.py`는 `rejected`를 `(type, id)`로 대조해 내용이 다르면 종료 코드 9로 실패한다. `--server`에 경로·`?`·`#`가 있으면 거절.
- 앱과 서버에 todo mate를 아는 코드는 없다(grep 확인). 스크립트는 `tools/todomate/`에만 있다.
- Ruling(총괄): macOS 앱을 직접 띄워 조작하거나 macOS 키체인에 닿는 실행은 하지 않는다. `xcodebuild test`(macOS)는 앱을 테스트 호스트로 띄우지만 `XCTestConfigurationFilePath`가 있으면 `.test` 모드로 `InMemoryTokenStore`를 쓴다(`AppEnvironment.swift:30`) — A1에서 사용자 화면에 암호 창이 떴다 — 그 대가로 키체인 영속과 macOS 창 동작은 미확인.
- 남긴 Minor(앱): 주소가 같거나 잘못돼도 서버 저장이 세대를 올림(`SettingsViewModel`), 실행 중 앞으로 나오면 "끝난 뒤 한 번 더"가 없음, 거절 표시가 서버 변경·로그아웃 뒤에도 `.synced`까지 남음, 상세 화면이 열린 채 원격 삭제되면 빈 화면, "내일로"는 그 할 일 날짜 +1일, 미룬 루틴 할 일의 다음 날 후보가 그대로 뜸, 마지막 동기화 시각은 메모리에만, 카테고리 변경 시 sortOrder 재매김 없음.
- 남긴 Minor(이전): Bearer redact 없음, `changes.json`과 raw manifest 일치 검사 없음, 프롬프트에서 Ctrl-C 시 클립보드 경고 없음, 기존 `out/` chmod 안 함.
- 개발 환경에 남은 것: 로컬 compose 서버(`127.0.0.1:8080`)와 개발 DB의 픽스처·확인용 할 일, login 키체인의 진단 항목(service `com.thinkmuk.thinktodo.diag`).
- 남긴 테스트 구멍(앱 재확인): `savingAChangedServerStartsANewSession`은 `serverDidChange()` 호출이 하나만 있어도 통과, `update(from:to:)`의 미전송 표시와 카테고리를 nil로 바꾸는 경우 단언 없음, `TodoDetailView.save()`의 재시도는 뷰를 흉내 낸 테스트뿐.
- 총괄이 직접 고친 코드 2건(리뷰 없이 테스트로만 확인): `load.py`의 `--server` `?`·`#` 거절, `TodoService.update(from:to:)`의 공백만 다른 제목 처리.

## 사용자 결정: 묶음 1에서 남긴 문제 (2026-11-30)

- 로그인 시도 제한(서버 I1): S4에서 Caddy `rate_limit`으로 한다. 서버 코드에는 카운터를 넣지 않는다. Caddy 기본 빌드에 없는 플러그인이라 플러그인 포함 이미지를 빌드해야 하고, app 포트는 `127.0.0.1`에만 바인딩된 상태를 유지한다.
- 서버 DB 복원 시 since 역전(K2): 계약에 세대 값을 넣지 않는다. S4 운영 문서에 "복원 후 각 기기에서 로그아웃 후 다시 로그인(전체 다시 받기)" 절차를 적는다.
- 서버가 계속 거절하는 레코드: 격리나 버리기 수단을 만들지 않는다. 설정 화면 표시만 유지하고, 실제로 발생하면 그때 원인을 보고 고친다.
- 개발용 Docker 볼륨 `think-todo_db-data`와 이미지 `think-todo-app:latest`: 지우지 않는다.
- 남긴 것(편집 시트 수정 때 관찰): 이미 삭제된 카테고리·루틴을 다시 삭제해도 `onLocalChange`가 불린다. 시트가 열린 채 원격 삭제되면 제목이 "새 …"로 바뀌지만 저장은 편집 경로로 가서 "이미 삭제되었습니다"가 뜬다.
- M2 실제 덤프로 확인된 가정(사용자 보고, 2026-11-30): `date`는 3923건 전부 UTC 자정(하루 밀림 없음), 완료 필드는 `isDone`. 처음 보는 `title` 필드(169건)는 루틴의 원래 이름이고 실제 내용은 `content`에 있어 잃는 것 없음. 버린 것: 좋아요, 공개 범위, 사진·타이머 여부, `remindAt`(20건).

## 확인한 사실 (묶음 3)

- A6: 알림은 서버 없이 기기가 예약하는 로컬 알림이다. 7일치를 미리 걸어 두고 데이터가 바뀌면 다시 건다. 앱을 7일 넘게 열지 않으면 알림이 끊긴다. 테스트용 `InMemoryNotificationCenter.seedPending` 등이 제품 타깃에 들어 있다(정리 대상).
- A5: 위젯은 app group `group.com.thinkmuk.thinktodo`의 같은 SwiftData 파일을 자기 `SwiftDataStore`로 열고, `ToggleTodoIntent`가 직접 쓴 뒤 미전송 표시를 남긴다. 서버로 올리는 것은 앱이 다음에 동기화할 때다. 위젯은 네트워크를 쓰지 않는다.
- A5: 타임라인은 오늘·내일 두 항목이고 그다음 자정에 다시 읽는다. 자정은 `Calendar`의 날짜 덧셈으로 구한다.
- A5: `ToggleTodoIntent`는 `isDone`(목표 상태)을 받아 저장된 상태와 다를 때만 `toggleDone`을 부른다. 읽기와 쓰기 사이는 원자적이지 않다(위젯 프로세스 안에서만 열리는 짧은 틈).
- Ruling: 위젯이 쓴 것을 앱의 오래 사는 컨텍스트가 못 볼 수 있다는 리뷰 지적 → 컨테이너 둘을 같은 파일에 여는 테스트 4개로 재현을 시도했고 **재현되지 않았다**(수정 전 코드에서도 통과, 다시 fetch하면 갱신됨). 저장소 구조는 그대로 두고 테스트와 주석만 남겼다. 한계: 한 프로세스 안의 컨테이너 둘로 본 것이고 실제 두 프로세스로는 확인하지 않았다. 시뮬레이터에서 위젯 체크가 앱에 반영되는 것은 한 번 봤다.
- 받은 위치: `SyncEngine.resetPullPosition()`이 `lastPulledSeq`를 0으로 쓰고 세대 번호를 올린다. `pull()`은 병합 뒤와 번호를 쓴 직후 두 번 세대를 확인하고, 바뀌었으면 0을 다시 쓰고 `.offline`으로 끝낸다. 부르는 곳: `AppEnvironment.logout()`(토큰 삭제 뒤), `setServerURL`(출처가 바뀔 때만), 401 강제 로그아웃.
- 받은 위치: 초기화 쓰기가 실패하면 삼킨다. 계정 하나를 전제한다(다른 계정으로 로그인해도 로컬 데이터는 남는다).
- S4: `server/compose.prod.yaml`은 `DB_PASSWORD`, `APP_USERNAME`, `APP_PASSWORD_HASH`, `JWT_SECRET`, `DOMAIN` 다섯 변수가 필수다. 볼륨 이름은 `DB_VOLUME_NAME` 등 변수로 받아 개발 볼륨과 겹치지 않는다. app 포트는 밖으로 열지 않고 Caddy만 80·443을 연다. 운영 환경 파일 이름은 `prod.env`, 예시는 `server/prod.env.example`.
- S4: 로그인 시도 제한은 Caddy `rate_limit`으로 `/api/v1/auth/*`에 IP당 1분 10회. 서버 코드에는 카운터가 없다. Caddyfile은 이미지에 COPY한다.
- S4: `restore.sh`는 덤프의 끝 표식을 먼저 확인하고, 스키마를 지운 뒤 단일 트랜잭션으로 넣고, `server_seq`를 최댓값+1000으로 올린다. `--yes`가 없으면 `restore`를 직접 입력해야 진행한다. 복원 뒤에는 각 기기에서 로그아웃 후 다시 로그인한다(받은 위치가 0이 되어 전부 다시 받는다).
- S4: `deploy.sh`는 40자리 SHA만 받고 fetch → ff-only merge → `up --build --wait` → health 확인 순서다. `deploy.yml`의 deploy 잡은 `main`에서만 돈다(수동 실행 포함). VM의 `authorized_keys`가 배포 키의 명령을 이 스크립트 하나로 묶는다.
- S4: `JWT_SECRET`을 바꾸면 기존 액세스 토큰만 무효가 된다. 리프레시 토큰은 DB의 해시로 검증하므로 살아 있다.
- S4: 운영 구성의 로컬 시험은 `-p ttprod-test` 별도 프로젝트로만 했다. 개발 스택 `think-todo`와 볼륨 `think-todo_db-data`는 건드리지 않았다.
- 테스트 공백(기록만): `ToggleTodoIntent.perform` 자체, `onDataChanged`에서 알림 재예약으로 가는 배선, `SystemNotificationCenter`. `markPushed`의 읽고-쓰기 경합, 위젯에서 바꾼 것이 알림 내용에 늦게 반영되는 것, 위젯이 파일을 잡은 채 멈출 때의 0xdead10cc 위험도 리뷰에 나왔고 고치지 않았다.
- 시뮬레이터 iPhone 17에 시험 흔적이 남아 있다: 할 일 "Widget check A", "Widget check B"(11-30), "Widget check C"(12-01), 홈 화면 위젯, 켜 둔 아침 알림.

## 확인한 사실 (S4 Step 4 준비, 2026-12-01)

- 비공개 저장소 `ThinkMuk/think_todo`를 만들고 `main`만 push했다(`12e8ace`). 화면 개편 브랜치는 올리지 않았다. push 전에 추적 파일과 전체 이력에서 키·토큰·bcrypt 해시 패턴을 검사했고 걸린 것이 없었다.
- 저장소의 Actions를 꺼 두었다. `deploy.yml`이 `main` push마다 돌고 VM·Secrets가 없으면 deploy 잡이 실패하기 때문이다. VM과 Secrets를 준비한 뒤 저장소 Settings → Actions에서 다시 켠다.
- 호스팅은 이때 미정이었다(이후 정해짐: 아래 '호스팅 결정과 VM 준비'). 사용자가 무료 방식을 검토 중이었다(후보: GCP e2-micro VM에 지금 구성 그대로 / Supabase DB + Cloud Run). 도메인은 무료 DDNS 이름으로 정했다.
- 사용자 결정(2026-12-01, 상위 세션 전달): 로그인 화면·비밀번호·토큰 갱신을 없애고 서버 환경 변수의 고정 키를 앱 설정에 한 번 넣는 방식으로 바꾼다. 별도 세션·브랜치가 진행한다. 그 브랜치가 `main`에 들어갈 때까지 이 세션은 `server/src/**/auth/*`, `server/prod.env.example`, `server/compose.prod.yaml`, `docs/deploy.md`, `docs/sync-contract.md`, 코어 `Network/*`, 앱 `Settings/*`·`AppEnvironment.swift`·`KeychainTokenStore.swift`·`SyncScheduler.swift`·`RootView.swift`, `tools/todomate/load.py`를 고치지 않는다.
- 실제로 VM에 올리는 것은 로그인 제거가 `main`에 들어간 뒤로 미룬다(환경 변수·적재 절차가 바뀐다). 호스팅 선택과 계정·인스턴스 준비는 그 전에 해도 된다. 결정 28(Caddy 로그인 시도 제한)과 `docs/deploy.md`에 기기 로컬 저장소 비우기 절차를 적는 일은 그 뒤에 다시 본다.

## 병합과 남은 일 (2026-12-01)

- 로컬 `main`에 병합됨(상위 세션, 사용자 승인 "병합, push는 안 함"): `08d517d` 로그인 제거(`claude/remove-login-343dc1`), `5b87dcf` 디자인 시스템(`claude/design-system-23b831`). 화면 개편(`claude/screen-structure-6fc907`)도 `main`에 들어 있다. `origin/main`은 `5bd0d4f`에 머물러 있다.
- 병합 후 확인(상위 세션 보고, 이 세션이 다시 돌리지 않음): 코어 253개, 앱 269개(macOS) 통과, iPhone 17 시뮬레이터 빌드·실행. 서버 336개, 적재 도구 171개는 병합 전 브랜치에서 통과.
- 인증: 서버는 `APP_API_KEY`(32자 이상의 보이는 ASCII) Bearer 키 하나. 로그인·리프레시 엔드포인트와 `refresh_tokens` 테이블(Flyway V2로 삭제)이 없다. 앱은 설정에서 주소와 키를 넣는다. 키가 없으면 로컬 전용. 결정 29.
- 요청 제한: Caddy가 health를 뺀 모든 요청을 IP당 1분 120회로 제한(`server/Caddyfile`). 결정 28을 대체한다. 제한 중에는 맞는 키도 429.
- 받은 위치 0 초기화는 주소나 키가 바뀔 때 일어난다(결정 27의 "로그아웃"을 대체).
- 디자인: `DesignTokens.Palette`·`Components/`·`-gallery`. 달력 칸 B(높이 54), 글자 버튼은 편집·완료·미루기뿐. 결정 30. 기존 화면에 입히는 일은 `apply-design` 세션(브랜치 `claude/apply-design-3af838`)이 진행 중이고 `app/ThinkTodo/` 아래 뷰 파일과 위젯은 그 세션 소유다.
- 이 병합으로 앞의 기록 중 낡은 것: `prod.env`의 필수 변수 목록(`APP_USERNAME`, `APP_PASSWORD_HASH`, `JWT_SECRET` → `APP_API_KEY`), "복원 뒤 기기에서 로그아웃 후 다시 로그인", `/api/v1/auth/*` 1분 10회 제한. 배포는 지금의 `docs/deploy.md`를 따른다.

남은 일(로그인 제거 보고서의 "후속 과제"·"알려진 한계", 디자인 보고서의 "확인하지 못한 것"):

- `server/.env.example`: 옛 로그인 변수 4건이 남아 있고 `APP_API_KEY` 줄이 없다. 훅이 읽기를 막아 사용자가 직접 고쳐야 한다. 개발용 환경 파일에도 `APP_API_KEY`가 없으면 로컬 서버가 뜨지 않는다.
- 서버를 옮기거나 비워도 이미 올린 레코드는 다시 올라가지 않는다(시뮬레이터에서 확인됨). 운영 전환 전 기기 로컬 저장소 비우기 절차를 `docs/deploy.md`에 적는 일은 여전히 대기.
- 기기에 남은 옛 키체인 항목(`tokens`)을 지우지 않는다. 키체인 접근성 지정은 iOS에만 들어갔다.
- 앱은 429를 일반 실패(offline)로 취급하고 따로 표시하지 않는다.
- 서버에 경로 변형(`;`, `//`, `%2f`)으로 health 예외를 우회하는 요청의 테스트가 없다.
- 문서 표기 차이: 틀린 키 허용 횟수가 계획 문서 "9회", 배포 문서 "8~9회".
- 확인하지 못한 것: macOS 앱 실행과 macOS 키체인, 실제 VM·도메인·인증서, http 평문 경고 문구의 화면 표시, 44pt 터치 영역과 맥 커서 동작, 맥 달력 원 어긋남(재현 실패).
- S4 Step 4(실제 배포)는 로그인 제거가 `main`에 들어왔으므로 진행할 수 있다. 호스팅은 Oracle Cloud Always Free, VM은 E2.1.Micro(1GB)로 정해졌다(아래 '호스팅 결정과 VM 준비'). 배포 전에 `main`을 push하고 저장소 Actions를 다시 켜야 한다(push는 사용자 확인 뒤).

## 호스팅 결정과 VM 준비 (2026-12-01)

사용자가 확정한 사실이다. 제품 결정은 `thoughts.md` 31번, 운영 절차는 `docs/deploy.md` 1장에 있다.

- 호스팅: Oracle Cloud Always Free. Upgrade·Pay As You Go로 전환하지 않는다(전환하지 않으면 과금되지 않는다). 사용자의 1순위는 "항상 무료 플랜으로 돈 안 나가게 내 앱을 쓰는 것"이다.
- 홈 리전: Japan Central (Osaka) `ap-osaka-1`. 가입 화면에 한국 리전(춘천·서울)이 나오지 않아 오사카를 골랐다.
- 처음 계획은 `VM.Standard.A1.Flex`(ARM, 2 OCPU·12GB). Create를 3번 눌렀고 3번 다 "Out of capacity for shape VM.Standard.A1.Flex in availability domain AD-1"로 실패했다. 재시도 스크립트는 쓰지 않기로 했다. 사용자에게 물어 `VM.Standard.E2.1.Micro`(x86_64, 1 OCPU 버스트형, 메모리 1GB, Always Free-eligible)로 만들었다. 나중에 A1이 잡히면 백업·복원(`docs/deploy.md` 6장)으로 옮긴다.
- 만든 자원: VCN `think-todo-vcn`(10.0.0.0/16), `public subnet-think-todo-vcn`(10.0.0.0/24), 인터넷 게이트웨이. 기본 보안 목록 인그레스는 TCP 22, TCP 80, TCP 443, UDP 443(모두 0.0.0.0/0)과 기본 ICMP 2개.
- 인스턴스: 이름 `think-todo`, AD-1, Canonical Ubuntu 24.04, 기본 부트 볼륨(추가 볼륨 없음), 공인 IPv4 하나, 접속 사용자 `ubuntu`. SSH는 사용자의 공개키를 등록했다(OCI의 키 쌍 생성 기능은 쓰지 않음). 상태 Running, 맥에서 22번 포트 도달 확인. IP 값은 여기에 적지 않았다(OCI 콘솔에서 본다).
- 공인 IP는 ephemeral(임시)이다. OCI 문서 기준으로 정지·재시작에는 유지되고 인스턴스를 종료(terminate)하면 사라진다(직접 재시작해 확인하지는 않았다). A1로 옮기면 IP가 바뀌므로 DDNS 레코드를 새 IP로 고쳐야 한다.
- 구성(`server/compose.prod.yaml`)은 이미 1GB를 가정한다: JVM `-Xmx256m -XX:+UseSerialGC`, PostgreSQL `shared_buffers=64MB`, `max_connections=30`. 구성은 고치지 않았다. 이미지는 VM에서 빌드한다(바꾸지 않음). 첫 빌드 시간을 재 보고 너무 느리거나 실패하면 그때 다른 곳에서 빌드하는 방식을 검토한다.
- 도메인: 무료 DDNS 이름을 쓰기로 했다. 계정과 이름은 사용자가 만든다. 아직 없다.
- LLM 방향(사용자 의견, 확정은 2단계 설계 때): 서버 VM에는 LLM을 올리지 않는다. 2단계 브리핑은 맥에서 Claude 헤드리스로 정리해 앱으로 보내는 쪽, 3단계 챗봇은 사용자의 Claude API 키를 쓰는 쪽.
- 문서 반영: `thoughts.md` 31번, `docs/deploy.md` 1장(소절 "Oracle Cloud에서 주의할 것" 추가, 첫 문단 교체)·4장(첫 빌드 순서 한 줄)·11장(확인하지 못한 것 추가).
- `docs/deploy.md` 9장에 "주소를 넣기 전에: 기기의 로컬 저장소 비우기"를 넣었다(2026-12-03). 경로는 코드와 맥의 폴더 목록으로 확인했고, 명령 실행과 iOS 쪽은 확인하지 못했다(같은 문서 11장).

아직 안 한 것(2026-12-01):

- VM 안 설정: 스왑, iptables(80/tcp·443/tcp·443/udp를 열고 저장 — Docker 설치 전에), Docker. iptables 명령은 실제 VM에서 돌려 보지 않았다.
- 저장소 clone, `prod.env`, DDNS 이름과 레코드, 첫 기동(1GB라 `build caddy`, `build app`, `up -d` 순서로 나눠서), TLS 확인, 백업(rclone), Actions 배포 키·Secrets, 저장소 Actions 다시 켜기(지금 꺼져 있음).
- 그 뒤 적재(`load.py`)는 미결 표의 'S4 뒤' 행.

VM 첫 빌드 결과(2026-12-01, 사용자가 VM에서 실행):

- 스왑 2GB, iptables, Docker, deploy key, clone, `prod.env`까지 사용자가 마쳤다.
- E2.1.Micro(1GB)에서 이미지 빌드가 둘 다 성공했다. `build caddy`(xcaddy) 22분 4초, `build app`(Maven) 7분 19초. 순차로 돌렸다. OOM은 없었다.
- DDNS 이름은 `think-todo.duckdns.org`. Mac에서 `dig`로 A 레코드가 VM 공인 IP를 가리키고 AAAA가 없음을 확인했다(기본 리졸버, 8.8.8.8 둘 다).
- 첫 기동 성공(사용자가 `up -d` 실행). Mac에서 확인한 것: `https://think-todo.duckdns.org/api/v1/health` 200 `{"status":"ok"}`, 인증서 Let's Encrypt(2026-12-01 발급, 2027-03-01 만료), http는 308로 https에 넘어감, 키 없는 요청·틀린 키 요청은 401, `/actuator/*`도 401, 같은 IP에서 130회 연속 요청하면 120회 언저리부터 429(health는 제한 밖이라 200).
- 인증서가 발급되자 몇 분 안에 스캐너들이 `/.git/HEAD`, `/backup.sql` 같은 경로를 훑었다(인증서 투명성 로그로 이름이 공개되기 때문). 전부 401로 끝났다. 정상이다.
- 확인하지 못한 것: `up -d` 소요 시간과 기동 뒤 메모리(`free -m`) — 사용자에게 값을 받지 못했다. 올바른 키로 200이 나오는지(키는 사용자만 안다).
- 아직 안 한 것: 백업(rclone), Actions 배포 키·Secrets, `deploy.sh` 수동 1회, Actions 다시 켜기, 적재.

## 백업 설정 진행 (2026-12-01)

- VM: rclone 설치, 리모트 `backup`(Google Drive, scope `drive.file`, rclone 공용 client_id). `backup.sh` 수동 1회 성공 — `backup:think-todo`에 덤프 1개(1481바이트) 확인.
- rclone 공용 client_id는 2026년 중 종료(rclone NOTICE) → 본인 OAuth client_id로 교체하기로 함.
- Google Cloud 프로젝트 `think-todo-backup`: Drive API 사용 설정 확인(Status Enabled), OAuth 구성(External) 생성, Data Access에 `drive.file`(non-sensitive) 저장 확인.
- 막힌 곳: Audience의 "Publish app" 비활성 — "Branding 페이지 구성을 완료하라". 필수(*) 칸은 다 찼음. 포럼 사례상 홈페이지·개인정보처리방침 URL이 있어야 프로덕션 게시 가능(Google 공식 확인은 못 함). Testing 상태로 두면 refresh token이 7일마다 만료.
- 아직 안 한 것: 게시, 데스크톱 OAuth 클라이언트 발급, VM 리모트 교체, cron 등록 확인.

## Google OAuth 프로덕션 게시 (2026-12-01)

- 선택: 서버 Caddy에 안내 페이지를 띄워 게시 요건(홈페이지·개인정보처리방침 URL)을 채운다. 커밋 `b71deae` — `server/Caddyfile`에 `/`(홈), `/privacy` 정적 응답 추가, 나머지는 그대로 app으로 프록시.
- 로컬(`ttprod-test`)·운영 확인: `/`·`/privacy` 200 HTML, `/api/v1/health` 200, 키 없는 `/api/v1/sync/pull` 401. `/privacy/`(끝 슬래시)는 app으로 넘어가 401.
- VM 반영: `git pull --ff-only` → `docker compose ... build caddy` → `up -d --no-build caddy`(사용자 실행). app·db는 건드리지 않음.
- Branding: 홈페이지 `https://think-todo.duckdns.org/`, 개인정보처리방침 `https://think-todo.duckdns.org/privacy`, Authorized domain `think-todo.duckdns.org` — 저장됨(재로드 확인). URL을 넣자 "Missing domain" 안내가 나와 Authorized domain 등록이 필요했다. `duckdns.org` 하위 이름은 거부되지 않았다.
- Audience: Publish app 활성화 → 확인 창("10개 초과 도메인·로고·민감 범위면 심사 필요")에 추가 동의 없음 → Confirm → 상태 **In production**. 심사 제출 없음.
- 남은 것: 데스크톱 앱 클라이언트(`rclone-vm`) Create와 secret 복사(사용자), VM rclone 리모트의 client_id 교체·재인증, 백업 재실행, cron 확인.
- (같은 날 완료) 데스크톱 앱 클라이언트 `rclone-vm` 발급(사용자), VM rclone 리모트 `backup`을 본인 client_id로 교체·재인증. 공용 client_id NOTICE 사라짐.
- 교체 직후 `rclone ls backup:think-todo` → `directory not found`: `drive.file`은 그 client_id가 만든 것만 보여서 옛 폴더가 안 보인다(정상). `backup.sh` 재실행으로 새 폴더 생성, `thinktodo-20261201T051806Z.sql.gz`(1477바이트) 업로드 확인. Drive에는 같은 이름 폴더가 둘(옛 것은 사용자가 지워도 됨).
- cron 등록 확인(`crontab -l`): `PATH`, `BACKUP_RCLONE_REMOTE=backup:think-todo`, `BACKUP_KEEP=14`, `17 3 * * *` backup.sh → `~/think-todo-backups/backup.log`. 백업 설정 완료. 복원 시험은 아직.

## GitHub Actions 자동 배포 (2026-12-01)

- 배포 전용 키(사용자가 Mac에서 생성)를 VM `authorized_keys`에 `restrict,command=".../deploy.sh"`로 등록. 그 키로 수동 배포 1회 성공: 접속해도 `deploy.sh`만 실행됐고, 이미지 빌드 뒤 세 컨테이너 Healthy, `{"status":"ok"}`, "배포 완료: f728da6…".
- Secrets 4개 등록(사용자, `gh secret set`): `DEPLOY_SSH_KEY`, `DEPLOY_KNOWN_HOSTS`, `DEPLOY_HOST`(도메인), `DEPLOY_USER`. 이름 4개 확인 뒤 저장소 Actions를 켰다(`enabled: true`, `allowed_actions: all`). Mac의 키 파일은 사용자가 지웠다(사용자 확인). 배포 비밀키 사본은 GitHub Secret에만 남는다.
- 워크플로 `deploy` 수동 실행(workflow_dispatch, run 46582979315) 통과: test 잡 57초, deploy 잡 15초, 전체 1분 21초. 로그 끝 `{"status":"ok"}`, "배포 완료: f728da625b149b837c9a60356e65d7a024d35f23". 직후 공개 주소 health 200, 키 없는 pull 401.
- GitHub 러너에서 VM 22번으로 SSH가 닿았다(OCI 보안 목록·호스트 키 일치 확인됨).
- 바뀐 것 없는 재배포: 빌드 단계 전부 `CACHED`, 컨테이너는 `Running` 그대로였고 Recreate 줄이 없다. `deploy.sh`가 `BUILDX_NO_DEFAULT_ATTESTATIONS=1`을 넣고 돈 결과다. 그 값 없이 손으로 `up -d --build`를 돌리면 이 VM에서도 매번 교체되는지는 보지 않았다.
- 경고 1건: `actions/setup-java@v4` deprecated(v5로 올리라는 안내). 동작에는 영향 없음. 후속으로 남김.
- push 트리거(`server/` 변경 push)로 도는 것은 아직 보지 않았다. 수동 실행만 확인.
- 배포 구성 다이어그램: `docs/deploy-architecture.svg`.


## 디자인 적용 병합 (2026-12-01)

- 상위 세션이 사용자 승인으로 `claude/apply-design-3af838`을 로컬 `main`에 병합했다. 병합 커밋 `212a705`. push하지 않았다.
- 전달받은 것(이 세션이 다시 돌리지 않음): 병합 뒤 맥 테스트 331개 통과.
- 바뀐 범위: 앱·위젯·테스트, `app/project.yml`, `docs/superpowers/plans/2026-12-01-apply-design.md`, `design-gallery/applied/`. `server/`, `tools/`, `app/Packages/`(코어 패키지)는 `origin/main`과 차이가 없다(`git diff --stat origin/main..main -- server tools app/Packages` 출력 0줄).
- 그래서 이 상태를 push해도 `server/` 변경이 없어 Actions 배포 조건에 걸리지 않는다. 실제 push에서 확인한 것은 아니다.
- 로컬 `main`은 `origin/main`보다 앞서 있다. push는 사용자가 말할 때만 한다.
- 디자인 적용 세션의 원장은 `docs/superpowers/plans/2026-12-01-apply-design.md`, 결정 기록은 `thoughts.md` 33~35, 일하는 방식은 `ai-workflow.md` 08.
- 사용자 확인으로 남은 것: 맥 최소 창 폭(1000)에서 달력+상세 칸, 포커스 테두리 켜짐/꺼짐, 행 이동 때 호버 면, VoiceOver.
- 2026-12-01부터 커밋 메시지에 `Co-Authored-By` 줄을 넣지 않는다(사용자 지시, 전역 `CLAUDE.md`에 규칙 추가). 이전 커밋은 그대로 둔다.

## 오늘 브리핑 페이지: 설계·계획 (2026-12-01)

- 설계 문서 `docs/superpowers/specs/2026-12-01-today-briefing-design.md`. 사용자 승인 2026-12-01(상위 세션 전달). 커밋 `3939577`, `1d382a9`에서 7.1을 고쳤다(밀린 일 조회가 끝낸 것도 포함).
- 구현 계획 `docs/superpowers/plans/2026-12-01-today-briefing.md`, 커밋 `1d382a9`.
- 구현은 디자인 적용 세션(`claude/apply-design-3af838`)에서 진행 중. 병합·push는 승인받지 않았다.
- 이 세션이 한 것: 설계 문서 3·4.5·4.6·5·6·7·9절을 읽어 기록과 맞춤. 코드 변경 없음.
- 결정 기록은 `thoughts.md` 36~39, 일하는 방식은 `ai-workflow.md` 09.
- 구현 때 확인하기로 한 것(미확인): 맥 팝오버가 저장 실패 시 글을 지키는지(못 지키면 시트), ⌘N이 "새 창"과 겹치지 않는지.

## 오늘 브리핑 리뉴얼 병합 (2026-12-01)

- 상위 세션이 로컬 `main`에 병합했다. 병합 커밋 `8faaceb`. push하지 않았다. `573738c..8faaceb`는 17개 커밋(`43bc927` ~ `8faaceb`).
- `server/`와 `tools/`는 `origin/main`과 차이가 없다(`git diff --stat origin/main..main -- server tools` 출력 0줄, 이 세션 확인). 코어 패키지는 바뀌었다(`43bc927` 지난 14일의 할 일 조회).
- 전달받은 것(이 세션이 다시 돌리지 않음): 총괄 검증으로 코어 261개, 앱 374개 테스트 통과, iOS 시뮬레이터 확인. 병합 뒤 `main`에서 테스트를 다시 돌리지는 않았다.
- 계획과 달라진 것: 맥의 빠른 메모는 팝오버가 아니라 시트(폭 400). 끝낸 밀린 일을 미루면 자리 표시를 지운다(`46378b3`). 한 줄 요약은 카드 → 막대(`d8aadcd`) → 막대 없이 숫자 색(`fdf1c0d`).
- 맥에서 확인한 것(총괄, 사용자 승인, `-ThinkTodoIsolated -seedDemo`, 서버·키 미입력):
  - 오늘 화면 레이아웃과 요약 줄.
  - `+`와 메뉴 "새 할 일"이 빠른 메모 시트를 연다.
  - 추가 버튼으로 저장하면 시트가 남아 이어 적는다.
  - 글이 있는 채 닫기 버튼을 누르면 저장하고 닫힌다.
  - 밀린 일을 체크하면 자리에 남고 문장이 바뀐다.
  - File 메뉴에 "새 창"이 없다.
- 확인하지 못한 것:
  - 맥에서 return, esc, ⌘N 키 입력 자체(백그라운드 조작으로 키 전달 불가).
  - 맥의 딥링크 `thinktodo://add`.
  - 가장 큰 글자 크기에서의 요약 줄.
  - 병합 뒤 `main`에서의 테스트 재실행.
  - `46378b3`의 동작은 테스트로만 확인(시뮬레이터 확인은 수정 전).
  - 빠른 메모 저장 실패 시 알림·글 유지, 자정 넘김(테스트·코드 리뷰 수준).
  - iOS에서 상세로 들어갈 때 목록 정리가 돌아, 방금 체크한 행이 돌아왔을 때 옮겨져 있을 수 있다.
  - `briefing-deeplink-open.png`는 열어 보지 않고 커밋됐다. 라이트 모드·큰 화면 캡처 없음.
- 후속 후보(고치지 않음):
  1. 접근성 큰 글자에서 오늘 탭 헤더 날짜가 "12월 1 / 일 화요일"로 갈라진다.
  2. `TodoDetailView`의 `PostponeMenu(today: CalendarDate.today())`가 자정 직후 목록의 `todayDate`와 잠깐 어긋날 수 있다.
  3. `keepingCountsTogether`가 숫자 뒤 구두점에도 결합자를 넣는다(`isLetter`로 좁힐 수 있다).
  4. `focusBorderWidth` 공용 상수화.
  5. 잠금화면 위젯 넓히기: 사용자 답 대기.
- 결정 기록은 `thoughts.md` 40~42, 일하는 방식은 `ai-workflow.md` 10. 구현 보고는 공유 노트의 `today-briefing-report.md`.

## 맥 리디자인·2차 리뉴얼 병합 (2026-12-02)

- 병합 커밋 `ddf5ec1`(로컬 `main`, push 안 함). `claude/mac-renewal-impl-57d42e`(tip `d792ce7`)를 `--no-ff`로 병합. 리디자인 브랜치 `claude/mac-redesign-5404b7`(tip `1845296`)의 31개 + 리뉴얼 14개 = 45개. 내가 확인: `aa6072d..1845296` 31, `1845296..d792ce7` 14, `ddf5ec1^{tree}` = `d792ce7^{tree}`(`039f0f4b`).
- `server/`·`tools/`는 `origin/main` 대비 diff 0줄(내가 확인). push해도 이 병합 때문에 운영 배포가 돌지는 않는다.
- 코어 패키지 변경: `app/Packages` 11개 파일, 2116줄 추가(`Feeds/`의 순수 함수).
- 내용: 한 주 띠·전날/다음 날 칸·넓은 창 곁 칸·차오르는 원 제거. 사이드바(큰 날짜, 진행 링, 달력, 이번 주 카테고리) / 오늘 칸 / 읽을거리(GeekNews → Hacker News → 매일메일) / 채용공고(사람인 Open API, `stock=kospi+kosdaq`, 키는 Keychain). 자소설닷컴은 브라우저로 여는 링크만. 창 폭 1440 미만은 `[읽을거리 | 채용]` 전환.
- 검증(총괄이 직접 했다고 전달받음, 내가 다시 돌리지 않음): 코어 346, 맥 725(53 스위트) 통과, iOS 시뮬레이터 빌드 성공. 사용자 승인 아래 `-ThinkTodoIsolated`로 맥 앱을 띄워 넓은 창, 좁은 창, 날짜 고르기, 체크, 링 확인.
- 리뷰: `opus-reviewer` 1회(반드시 고칠 것 2, 고치면 좋은 것 3 → `b64b571`), 수정 중 드러난 두 건 `58d255f`, Sonnet diff 재리뷰.
- 미확인:
  - 읽을거리·채용 칸의 실제 내용(격리 모드는 요청을 내보내지 않는다).
  - 사람인 실제 응답(키 없음): `job_mid_cd` 이름, IT 상위 코드 2, 하루 500의 단위와 초기화 시각, 에러 본문 모양과 HTTP 상태, `Accept`로 JSON이 오는지, 14일치가 100건에 담기는지, `stock=kospi+kosdaq` 표기, `published_min`을 Unix 초로 보내도 되는지.
  - 사람인 가입 약관 전문(저장·캐시 제한이 있을 수 있음). 가입할 때 사용자가 확인.
  - 매일메일 frontend 목차의 줄 형식.
  - `KeychainAPIKeyStore`의 사람인 분기는 단위 테스트 없음.
- 남긴 한계(계획 파일 "남긴 한계"):
  - 밤새 켜 둔 앱이 앞으로 올 때 매일메일 질문이 다음 활성화까지 어제 것으로 남을 수 있다.
  - `MacRoot.onChange(of: todayDate)`는 테스트가 직접 덮지 못한다.
  - "키가 틀림" 뒤 새 키의 첫 받기가 네트워크 오류면 미확인 키로 저장해 둔 목록이 최대 6시간 보인다("미확인" 상태가 필요).
  - 한도에 걸린 날 키 읽기가 한 번 비었다 돌아오면 요청이 한 번 더 나간다.
- 사용자가 할 일: 사람인 가입·키 발급 → 맥 앱 설정 "채용공고" 구역에 입력 → "연결 확인".
- 다음: 위젯 2단계 구현 세션(설계 `docs/superpowers/specs/2026-12-02-widget-design.md`, 브랜치 `claude/widget-design-174670`).
- 근거: `docs/superpowers/plans/2026-12-02-mac-renewal-impl.md`(진행 기록), `docs/superpowers/specs/2026-12-01-mac-redesign-design.md`, `2026-12-02-mac-renewal-design.md`, `2026-12-02-mac-renewal-research.md`. 결정 기록은 `thoughts.md` 43~48, 일하는 방식은 `ai-workflow.md` 11.
