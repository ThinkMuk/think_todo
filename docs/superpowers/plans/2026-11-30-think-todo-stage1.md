# think_todo 1단계 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** todo mate 없이 Mac과 iPhone에서 일주일간 쓸 수 있는 todo 앱(할 일·메모·카테고리·루틴·미루기·달력·위젯·알림·동기화)과 개인 서버, 기록 이전 스크립트를 만든다.

**Architecture:** 앱은 항상 기기 안의 저장소를 읽고 쓰고, Spring Boot 서버는 기기 사이를 잇는 중계자다. 앱의 화면 밖 로직(모델, 루틴 판정, 병합, 동기화 엔진)은 Swift 로컬 패키지 `ThinkTodoCore`에 두어 앱을 빌드하지 않고 테스트한다. 앱·서버·스크립트 사이의 약속은 `docs/sync-contract.md` 하나로 고정한다.

**Tech Stack:** Swift 6 / SwiftUI / SwiftData / WidgetKit (iOS 17+, macOS 14+), XcodeGen · Java 21 / Spring Boot / Maven Wrapper / JdbcClient / Flyway / PostgreSQL 17 / Testcontainers · Docker Compose · Python 3 (이전 스크립트)

**Spec:** `docs/superpowers/specs/2026-11-30-think-todo-design.md` (1단계 범위: 6~10장, 13장) · **계약:** `docs/sync-contract.md`

## Global Constraints

- 계약 문서가 값 형식, 결정적 id, 병합 규칙, API를 정한다. 계약과 다르게 구현하지 않는다. 바꿔야 하면 작업을 멈추고 총괄에게 보고한다.
- 삭제는 항상 이긴다. 삭제 취소 기능은 만들지 않는다.
- 날짜는 달력 날짜(`YYYY-MM-DD`)다. 시각으로 바꿔 저장하거나 시간대 변환을 하지 않는다.
- 앱 화면은 서버 응답을 기다리지 않는다. 모든 읽기·쓰기는 로컬 저장소가 기준이다.
- 결정하지 않은 루틴 후보는 할 일이 아니다. 달력 완료 현황, 위젯, 알림 개수에 넣지 않는다.
- 2단계(브리핑), 3단계(챗봇) 코드는 만들지 않는다. 서버 패키지 자리도 미리 만들지 않는다.
- 1단계 화면은 시스템 기본 컴포넌트로 만들고, 색과 간격은 `DesignTokens.swift` 한곳에서만 정한다(바탕 `#191919`, 포인트 노랑 `#F2C94C`, 초록 `#6FCF97`).
- 비밀값(계정, JWT 비밀키, todo mate 비밀번호)은 저장소에 넣지 않는다. `.env`는 `.gitignore`에 둔다. (2026-12-01 결정으로 대체됨: docs/superpowers/plans/2026-12-01-remove-login.md)
- Swift 명령은 모두 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`를 앞에 붙인다(이 Mac의 기본 개발 도구 경로가 Command Line Tools라서 그렇다).
- 서버 통합 테스트는 Docker 데몬이 켜져 있어야 한다(2026-11-30 확인 시 꺼져 있었다).
- 커밋은 총괄만 한다. 서브에이전트는 커밋·브랜치 변경을 하지 않는다.

## Review Focus

1. **시간대가 바뀌거나 자정을 넘길 때:** "오늘"은 기기의 현재 달력 날짜이고, 저장된 할 일의 날짜는 시간대가 바뀌어도 그대로여야 한다. → Task C1 `calendarDateRoundTripIgnoresTimeZone`
2. **pull이 중간에 끊길 때:** 여러 쪽으로 나눠 받다가 실패해도, 다음 동기화가 마지막으로 성공한 번호부터 이어 받아 빠지는 레코드가 없어야 한다. → Task C4 `pullResumesFromLastCommittedSeqAfterFailure`
3. **push가 진행 중일 때 같은 할 일을 다시 고칠 때:** 나중 수정의 미전송 표시가 지워지면 안 된다. → Task C4 `editDuringPushStaysPending`
4. **동기화 도중 액세스 토큰이 만료될 때:** 리프레시 한 번 후 같은 요청을 다시 보내고, 사용자는 아무것도 느끼지 못해야 한다. → Task C5 `refreshesOnceOn401ThenRetries` (2026-12-01 결정으로 대체됨: docs/superpowers/plans/2026-12-01-remove-login.md)
5. **이전 스크립트를 두 번 실행할 때:** 할 일이 두 배가 되면 안 된다. → Task M3 `test_load_is_idempotent`

## Orchestration

총괄(메인 세션)이 계약·판단·최종 검증을 맡고, 구현은 서브에이전트가 한다.

| 역할        | 에이전트        | 맡는 일                                                            |
| ----------- | --------------- | ------------------------------------------------------------------ |
| 총괄        | 메인 세션       | 계약 결정, 작업 분배, 리뷰 결과 판단, 커밋, 최종 검증, thoughts.md |
| 구현        | `sonnet-coder`  | 작업별 코드와 테스트                                               |
| 리뷰·조사   | `opus-reviewer` | 묶음(서버 / 코어 / 앱)마다 전체 리뷰 1회, todo mate 선례 조사      |
| 수정 재확인 | `sonnet-coder`  | 리뷰 지적 수정분만 diff 범위로 재확인                              |
| 기계적 작업 | `haiku-chores`  | 폴더·설정 파일 생성, 이름 변경                                     |

**진행 순서 (같은 묶음 안의 줄은 동시에 실행)**

| 묶음 | 동시에 도는 작업                              | 시작 조건          |
| ---- | --------------------------------------------- | ------------------ |
| 0    | P0                                            | 사용자 확인        |
| 1    | 서버 S1→S2→S3 ∥ 코어 C1→C2→C3→C4→C5 ∥ 조사 M1 | P0                 |
| 2    | 앱 A1→A2→A3→A4 ∥ 이전 M2→M3                   | 코어 리뷰 통과, S3 |
| 3    | A5(위젯) ∥ A6(알림) ∥ S4(배포 구성)           | A4                 |
| 4    | E1(끝단 검증) → E2(실사용 시작)               | 묶음 3             |

- 한 묶음 안의 줄들은 서로 다른 폴더만 건드린다(`server/`, `app/Packages/`, `app/ThinkTodo*/`, `tools/`, `docs/`). 같은 파일을 두 에이전트가 동시에 고치지 않는다.
- 서브에이전트 보고는 "바꾼 파일 + 스스로 내린 판단"만 받는다.
- 확정된 사실과 작업 상태는 `docs/superpowers/plans/2026-11-30-stage1-ledger.md`에 즉시 적는다. 세션이 바뀌면 이 계획, 계약, ledger만 읽고 이어간다.

---

### Task P0: 저장소 준비

**Files:** Create `.gitignore`, `docs/superpowers/plans/2026-11-30-stage1-ledger.md`, 폴더 `app/`, `server/`, `tools/`

- [ ] **Step 1:** 사용자 확인 후 `git init -b main`. `.gitignore`에 `.env`, `build/`, `target/`, `.build/`, `DerivedData/`, `*.xcuserstate`, `xcuserdata/`, `tools/todomate/raw/`, `.DS_Store`를 넣는다.
- [ ] **Step 2:** 사용자 확인 후 `brew install xcodegen`.
- [ ] **Step 3:** 사전 조건 확인. `DEVELOPER_DIR=… xcodebuild -version` → `Xcode 26.4.1`. `DEVELOPER_DIR=… xcrun simctl list devices available | grep iPhone` → 한 줄 이상(없으면 사용자에게 Xcode > Settings > Components에서 iOS 플랫폼 설치 요청). `docker info` → 서버 버전 출력(없으면 Docker Desktop 실행 요청).
- [ ] **Step 4:** ledger에 확인 결과와 선택한 Spring Boot 버전(start.spring.io 기준 Java 21을 지원하는 최신 정식 버전)을 적고 첫 커밋.

---

## 서버 (`server/`)

패키지 루트 `com.thinktodo`. JPA를 쓰지 않고 `JdbcClient`로 SQL을 직접 쓴다(병합 규칙이 행 단위 조건이라 SQL이 가장 분명하다).

### Task S1: 프로젝트 뼈대와 스키마

**Files:**

- Create: `server/pom.xml`, `server/mvnw`, `server/src/main/java/com/thinktodo/ThinkTodoApplication.java`, `server/src/main/java/com/thinktodo/common/HealthController.java`, `server/src/main/resources/application.yml`, `server/src/main/resources/db/migration/V1__init.sql`, `server/Dockerfile`, `server/compose.yaml`, `server/.env.example`
- Test: `server/src/test/java/com/thinktodo/IntegrationTestBase.java`, `server/src/test/java/com/thinktodo/common/HealthControllerTest.java`

**Interfaces:**

- Produces: 테이블 `categories`, `todos`, `routines`, `routine_skips`(계약 2장 필드를 snake_case로, `id uuid primary key`, 시각은 `timestamptz(3)`, 날짜는 `date`, `weekdays smallint[]`, `server_seq bigint not null` + 인덱스), 시퀀스 `server_seq`, 테이블 `refresh_tokens(token_hash text primary key, expires_at timestamptz, created_at timestamptz)`. `IntegrationTestBase`는 Testcontainers `postgres:17`을 띄우고 각 테스트 전에 모든 테이블을 비운다. (2026-12-01 결정으로 대체됨: docs/superpowers/plans/2026-12-01-remove-login.md)
- 환경 변수: `DB_URL`, `DB_USER`, `DB_PASSWORD`, `APP_USERNAME`, `APP_PASSWORD_HASH`, `JWT_SECRET`. (2026-12-01 결정으로 대체됨: docs/superpowers/plans/2026-12-01-remove-login.md)

- [ ] **Step 1:** `HealthControllerTest.healthReturnsOk` 작성 — `GET /api/v1/health` → 200, 본문 `{"status":"ok"}`.
- [ ] **Step 2:** `cd server && ./mvnw -q test` → 실패 확인.
- [ ] **Step 3:** 뼈대, Flyway 스키마, `HealthController` 구현. `compose.yaml`은 `db`(postgres:17, 볼륨)와 `app` 두 서비스.
- [ ] **Step 4:** `./mvnw -q test 2>&1 | tail -30` → `BUILD SUCCESS`. `docker compose up -d --build && curl -s localhost:8080/api/v1/health` → `{"status":"ok"}`.

### Task S2: 인증

(2026-12-01 결정으로 대체됨: docs/superpowers/plans/2026-12-01-remove-login.md)

**Files:**

- Create: `server/src/main/java/com/thinktodo/auth/{AuthController,AuthService,TokenService,RefreshTokenRepository,SecurityConfig,AuthProperties}.java`
- Test: `server/src/test/java/com/thinktodo/auth/AuthControllerTest.java`

**Interfaces:**

- Produces: 계약 5장의 `/auth/login`, `/auth/refresh`. `/api/v1/health`와 `/api/v1/auth/**` 외 모든 경로는 Bearer 토큰 필요. 테스트용 `IntegrationTestBase.accessToken()` (유효한 토큰 문자열 반환).

- [ ] **Step 1:** 테스트 작성
  - `loginWithCorrectPasswordReturnsTokens` — 200, 세 필드 모두 존재, `accessExpiresAt`이 지금부터 14~16분 사이
  - `loginWithWrongPasswordReturns401`
  - `protectedEndpointWithoutTokenReturns401` — `GET /api/v1/sync/pull`
  - `refreshRotatesToken` — 새 토큰 반환, **이전 리프레시 토큰으로 다시 부르면 401**
  - `expiredAccessTokenReturns401` — 시계를 16분 뒤로(`Clock` 빈 주입)
- [ ] **Step 2:** 실패 확인 → **Step 3:** 구현(`Clock`을 빈으로 주입해 시간 테스트 가능하게) → **Step 4:** `./mvnw -q test 2>&1 | tail -30` → `BUILD SUCCESS`.

### Task S3: 동기화 push / pull

**Files:**

- Create: `server/src/main/java/com/thinktodo/sync/{SyncController,SyncService,MergeRule,RecordType,SyncRepository}.java`, `server/src/main/java/com/thinktodo/sync/dto/{CategoryDto,TodoDto,RoutineDto,RoutineSkipDto,ChangeSet,PushRequest,PushResponse,PullResponse}.java`, `server/src/main/java/com/thinktodo/sync/DeterministicIds.java`
- Test: `server/src/test/java/com/thinktodo/sync/{MergeRuleTest,SyncPushTest,SyncPullTest,DeterministicIdsTest,JsonFormatTest}.java`

**Interfaces:**

- Produces: `MergeRule.decide(Instant existingUpdatedAt, Instant existingDeletedAt, boolean existingPresent, Instant incomingUpdatedAt, Instant incomingDeletedAt) -> Decision{APPLY, IGNORE}` (계약 4장 표 그대로). `DeterministicIds.routineTodo(UUID routineId, LocalDate date) -> UUID`, `.routineSkip(...)`.
- push는 한 트랜잭션, 시작할 때 `pg_advisory_xact_lock` 하나를 잡는다. pull은 네 테이블에서 각각 `server_seq > since`를 `limit`개씩 읽어 합친 뒤 `server_seq` 순으로 앞에서 `limit`개만 돌려준다.

- [ ] **Step 1:** 테스트 작성
  - `MergeRuleTest` — 계약 4장 표의 다섯 줄을 한 줄씩(`deletedExistingIgnoresNewerIncoming`, `incomingDeleteAppliesEvenIfOlder` 포함)
  - `DeterministicIdsTest` — 계약 3장 검증값 두 개
  - `JsonFormatTest` — 시각이 `2026-11-30T05:04:51.349Z`로 들어가 같은 문자열로 나온다 / `.000Z`도 세 자리로 나온다 / `memo: null`이 키째 나온다 / weekdays `[1,7]` 왕복
  - `SyncPushTest`: `pushNewRecordsApplied` · `pushOlderUpdateIgnoredAndReturnedInRejected` · `pushSameRecordTwiceIsNoOp`(두 번째 응답 IGNORED, `serverSeq` 변화 없음) · `pushToDeletedRecordIgnored`(더 늦은 `updatedAt`으로 재생성 시도 → IGNORED, rejected에 삭제 상태) · `pushDeleteWinsOverNewerExisting` · `malformedRecordRejectsWholeBatch`(400, DB 변화 없음) · `over500RecordsReturns400` · `todoWithUnknownCategoryIdAccepted`
  - `SyncPullTest`: `pullSinceZeroReturnsEverythingInSeqOrder` · `pullReturnsOnlyAfterSince` · `pullIncludesDeleted` · `pullPaginates`(레코드 5개, limit 2 → 2·2·1, `hasMore` true·true·false, `nextSeq` 이어짐) · `pullWithNothingNewKeepsSince`
- [ ] **Step 2:** 실패 확인 → **Step 3:** 구현 → **Step 4:** `./mvnw -q test 2>&1 | tail -30` → `BUILD SUCCESS`.
- [ ] **Step 5:** 서버 묶음 전체 리뷰(`opus-reviewer`, 계약 대비) → 수정 → 재확인 → 총괄 커밋.

### Task S4: 배포 구성

**Files:** Create `server/compose.prod.yaml`(app + db + Caddy 자동 HTTPS), `server/Caddyfile`, `server/scripts/backup.sh`(`pg_dump`를 압축해 VM 밖 저장소로 올림), `.github/workflows/deploy.yml`, `docs/deploy.md`

- [ ] **Step 1:** 운영용 Compose와 Caddy 구성 작성. 로컬에서 `docker compose -f compose.prod.yaml config` → 오류 없음.
- [ ] **Step 2:** `docs/deploy.md`에 사용자가 직접 할 일을 순서대로 적는다: 클라우드 계정 생성과 VM 만들기(배포 시점에 무료 조건 재확인), 도메인 또는 무료 DDNS 연결, `.env` 작성, 백업 대상 저장소 준비.
- [ ] **Step 3:** 백업 스크립트를 로컬 Compose DB로 실행 → 덤프 파일 생성, 새 DB에 복원해 행 수 일치 확인.
- [ ] **Step 4:** 실제 VM 배포는 사용자 계정이 필요하다. 사용자와 함께 진행하고 `curl https://{도메인}/api/v1/health` → `{"status":"ok"}`.

---

## 코어 (`app/Packages/ThinkTodoCore/`)

타깃 두 개: `ThinkTodoCore`(순수 로직, Foundation·CryptoKit만 사용), `ThinkTodoPersistence`(SwiftData 저장소). 테스트 프레임워크는 Swift Testing. 실행: `cd app/Packages/ThinkTodoCore && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test 2>&1 | tail -30`.

### Task C1: 모델, 형식, 결정적 id, 병합 규칙

**Files:**

- Create: `Package.swift`, `Sources/ThinkTodoCore/Models/{CalendarDate,Records,RecordType}.swift`, `Sources/ThinkTodoCore/Models/ContractCoding.swift`, `Sources/ThinkTodoCore/Identity/DeterministicID.swift`, `Sources/ThinkTodoCore/Merge/MergeRule.swift`
- Test: `Tests/ThinkTodoCoreTests/{CalendarDateTests,ContractCodingTests,DeterministicIDTests,MergeRuleTests}.swift`

**Interfaces (Produces):**

```swift
public struct CalendarDate: Hashable, Comparable, Codable, Sendable {
  public init(year: Int, month: Int, day: Int)
  public init?(_ string: String)              // "YYYY-MM-DD"
  public var string: String
  public func adding(days: Int) -> CalendarDate
  public var isoWeekday: Int                  // 1=월 … 7=일
  public static func today(in timeZone: TimeZone = .current, now: Date = .now) -> CalendarDate
}
public enum RecordType: String, Codable, Sendable { case category, todo, routine, routineSkip }
public protocol SyncRecord: Codable, Equatable, Sendable, Identifiable {
  static var recordType: RecordType { get }
  var id: UUID { get }; var createdAt: Date { get }
  var updatedAt: Date { get set }; var deletedAt: Date? { get set }
}
public struct Category: SyncRecord      // name, color, sortOrder
public struct Todo: SyncRecord          // date, title, memo, categoryId, isDone, doneAt, sortOrder, routineId
public struct Routine: SyncRecord       // title, memo, categoryId, weekdays:[Int], startDate, sortOrder, isActive
public struct RoutineSkip: SyncRecord   // routineId, date
public enum ContractCoding { public static func encoder() -> JSONEncoder; public static func decoder() -> JSONDecoder
                             public static func truncatedToMillis(_ date: Date) -> Date }
public enum DeterministicID {
  public static func routineTodo(routineId: UUID, date: CalendarDate) -> UUID
  public static func routineSkip(routineId: UUID, date: CalendarDate) -> UUID
}
public enum MergeDecision: Sendable { case apply, ignore }
public func mergeDecision<R: SyncRecord>(existing: R?, incoming: R) -> MergeDecision
```

- [ ] **Step 1:** 테스트 작성
  - `calendarDateRoundTripIgnoresTimeZone` — `CalendarDate("2026-12-01")`의 `string`이 어떤 기본 시간대에서도 `"2026-12-01"` / `today(in: Asia/Seoul, now: 2026-11-30T15:30:00Z)` == `2026-12-01` / 같은 순간 `today(in: UTC)` == `2026-11-30`
  - `addingDaysCrossesMonthAndYear` · `isoWeekdayMondayIsOne`(2026-11-30 → 1)
  - `ContractCodingTests` — 서버 `JsonFormatTest`와 같은 네 가지 + `uuidEncodesLowercase` + `truncatedToMillisDropsSubMillis`
  - `DeterministicIDTests` — 계약 3장 검증값 두 개
  - `MergeRuleTests` — 계약 4장 표 다섯 줄
- [ ] **Step 2:** 실패 확인 → **Step 3:** 구현(UUID v5는 CryptoKit `Insecure.SHA1`) → **Step 4:** `swift test` 통과.

### Task C2: 루틴 판정과 하루 화면 계산

**Files:**

- Create: `Sources/ThinkTodoCore/Routine/RoutineRules.swift`, `Sources/ThinkTodoCore/Day/DaySnapshot.swift`
- Test: `Tests/ThinkTodoCoreTests/{RoutineRulesTests,DaySnapshotTests}.swift`

**Interfaces (Produces):**

```swift
public enum RoutineRules {
  /// todos, skips는 삭제 표시된 것까지 전부 넘긴다.
  public static func candidates(on date: CalendarDate, routines: [Routine],
                                todos: [Todo], skips: [RoutineSkip]) -> [Routine]
}
public struct DaySnapshot: Equatable, Sendable {
  public struct Group: Equatable, Sendable { public let category: Category?; public let todos: [Todo] }
  public let date: CalendarDate
  public let groups: [Group]          // 카테고리 sortOrder 순, 미분류(category == nil)는 맨 뒤
  public let candidates: [Routine]
  public var doneCount: Int; public var totalCount: Int   // 후보 제외
  public static func make(date: CalendarDate, categories: [Category], todos: [Todo],
                          routines: [Routine], skips: [RoutineSkip]) -> DaySnapshot
}
```

- [ ] **Step 1:** 테스트 작성
  - 후보: `showsOnMatchingWeekdayFromStartDate` · `hiddenBeforeStartDate` · `hiddenOnNonMatchingWeekday` · `showsOnFutureDate` · `staysOnPastUndecidedDate` · `hiddenWhenInactive` · `hiddenWhenRoutineDeleted` · `hiddenAfterAccept`(결정적 id의 Todo 존재) · `hiddenAfterAcceptedTodoDeleted`(삭제 표시된 Todo여도 숨김) · `hiddenAfterAcceptedTodoPostponed`(date가 달라도 id로 판정) · `hiddenAfterSkip` · `skipOnOneDayDoesNotAffectNext` · `deletedSkipStillHides`
  - 스냅샷: `groupsByCategoryInSortOrder` · `todoOfDeletedCategoryGoesToUncategorized` · `deletedTodosExcluded` · `countsExcludeCandidates` · `todosWithinGroupSortedBySortOrder`
- [ ] **Step 2~4:** 실패 확인 → 구현 → `swift test` 통과.

### Task C3: 로컬 저장소와 할 일 조작

**Files:**

- Create: `Sources/ThinkTodoCore/Store/{LocalStore,InMemoryStore}.swift`, `Sources/ThinkTodoCore/Usecases/TodoService.swift`, `Sources/ThinkTodoPersistence/{SwiftDataStore,StoredModels}.swift`
- Test: `Tests/ThinkTodoCoreTests/{TodoServiceTests,LocalStoreContractTests}.swift`, `Tests/ThinkTodoPersistenceTests/SwiftDataStoreTests.swift`

**Interfaces (Produces):**

```swift
public struct ChangeSet: Codable, Equatable, Sendable {
  public var categories: [Category]; public var todos: [Todo]
  public var routines: [Routine]; public var routineSkips: [RoutineSkip]
  public var isEmpty: Bool; public var count: Int
}
public protocol LocalStore: Sendable {
  func fetchAll() async throws -> ChangeSet                 // 삭제 표시 포함 전부
  func saveLocal(_ changes: ChangeSet) async throws         // 저장하고 미전송 표시
  func pending(limit: Int) async throws -> ChangeSet
  /// 보낸 레코드 중 updatedAt이 그대로인 것만 미전송 표시를 지운다.
  func markPushed(_ sent: ChangeSet) async throws
  /// 계약 4장 규칙으로 병합. 진 로컬 레코드는 미전송 표시도 지운다.
  func mergeRemote(_ changes: ChangeSet) async throws
  func lastPulledSeq() async throws -> Int64
  func setLastPulledSeq(_ seq: Int64) async throws
}
public actor InMemoryStore: LocalStore
public final class SwiftDataStore: LocalStore   // init(url: URL?) — nil이면 메모리
public struct TodoService: Sendable {
  public init(store: LocalStore, now: @escaping @Sendable () -> Date = { .now })
  public func addTodo(title: String, date: CalendarDate, categoryId: UUID?) async throws -> Todo
  public func update(_ todo: Todo) async throws            // updatedAt 갱신
  public func toggleDone(_ id: UUID) async throws
  public func delete(todo id: UUID) async throws
  public func postpone(_ id: UUID, to date: CalendarDate) async throws
  public func reorder(ids: [UUID]) async throws
  public func accept(routine: Routine, on date: CalendarDate) async throws -> Todo
  public func skip(routine: Routine, on date: CalendarDate) async throws
  public func save(category: Category) async throws; public func delete(category id: UUID) async throws
  public func save(routine: Routine) async throws;   public func delete(routine id: UUID) async throws
  public func day(_ date: CalendarDate) async throws -> DaySnapshot
  public func monthSummary(year: Int, month: Int) async throws -> [CalendarDate: (done: Int, total: Int)]
}
```

- 모든 변경(삭제 포함)은 `updatedAt = max(now, 이전 updatedAt + 1ms)`로 올린다(계약 6장 1번). `TodoServiceTests`에 `everyMutationIncludingDeleteAdvancesUpdatedAt`(시계를 고정해도 값이 커진다)를 넣는다.
- 새 Todo의 `sortOrder`는 그 날짜·카테고리에서 가장 큰 값 + 1. 제목은 앞뒤 공백을 지우고, 비면 오류를 던진다.

- [ ] **Step 1:** 테스트 작성
  - `LocalStoreContractTests`는 두 구현(`InMemoryStore`, 메모리 `SwiftDataStore`)에 같은 테스트를 돌린다: `saveLocalMarksPending` · `markPushedClearsOnlyUnchanged` · `mergeRemoteAppliesNewer` · `mergeRemoteKeepsNewerLocalPending` · `mergeRemoteDeleteWinsOverPendingLocalEdit`(미전송 표시도 사라짐) · `mergeRemoteNeverRevivesDeleted` · `lastPulledSeqPersists`
  - `TodoServiceTests`: `addTodoTrimsTitleAndRejectsEmpty` · `toggleDoneSetsAndClearsDoneAt` · `postponeMovesNotCopies`(원래 날짜 0개, 새 날짜 1개, id 동일) · `deleteSetsDeletedAt` · `acceptCreatesTodoWithDeterministicIdAndCopiesFields`(title·memo·categoryId·routineId) · `acceptTwiceCreatesOneTodo` · `skipCreatesSkipWithDeterministicId` · `deletingCategoryKeepsTodos` · `monthSummaryExcludesCandidatesAndDeleted`
  - `SwiftDataStoreTests`: `dataSurvivesReopen`(임시 파일 URL로 닫았다 다시 열기)
- [ ] **Step 2~4:** 실패 확인 → 구현 → `swift test` 통과.

### Task C4: 동기화 엔진

**Files:**

- Create: `Sources/ThinkTodoCore/Sync/{SyncAPI,SyncEngine}.swift`, `Tests/ThinkTodoCoreTests/Support/FakeServer.swift`
- Test: `Tests/ThinkTodoCoreTests/SyncEngineTests.swift`

**Interfaces (Produces):**

```swift
public enum PushStatus: String, Codable, Sendable { case applied = "APPLIED", ignored = "IGNORED" }
public struct PushResult: Sendable {
  public struct Item: Sendable { public let type: RecordType; public let id: UUID; public let status: PushStatus }
  public let results: [Item]
  public let rejected: ChangeSet   // 계약의 rejected 배열(type 포함)을 HTTPSyncAPI(C5)가 종류별로 나눠 담는다
  public let serverSeq: Int64
}
public struct PullResult: Codable, Sendable { public let changes: ChangeSet; public let nextSeq: Int64; public let hasMore: Bool }
public protocol SyncAPI: Sendable {
  func push(_ changes: ChangeSet) async throws -> PushResult
  func pull(since: Int64, limit: Int) async throws -> PullResult
}
public actor SyncEngine {
  public init(store: LocalStore, api: SyncAPI, batchSize: Int = 500)
  public enum Outcome: Sendable { case synced, offline, unauthorized }
  @discardableResult public func syncNow() async -> Outcome   // 동시에 불려도 한 번만 실행
}
```

- `FakeServer`는 `SyncAPI`를 구현하는 테스트용 서버로, 계약 4·5장을 메모리에서 그대로 따른다(서버 변경 번호 포함). 실패를 주입할 수 있다(`failNextPush`, `failPullAfterPages(n)`, 호출 가로채기 훅).
- `lastPulledSeq`는 쪽마다 병합이 끝난 뒤에 저장한다.

- [ ] **Step 1:** 테스트 작성(기기 둘 = 저장소 둘 + 엔진 둘 + `FakeServer` 하나)
  - `offlineCreatedItemUploadsLater`
  - `laterEditWinsAcrossDevices`
  - `deletedItemDoesNotReviveOnOtherDevice`
  - `bothDevicesAcceptSameRoutineYieldsOneTodo`
  - `deletedRoutineTodoNotRevivedByLateAccept` — A가 수락 후 삭제·동기화, 오프라인이던 B가 수락 후 동기화 → 양쪽 모두 삭제 상태, 후보로도 안 돌아옴
  - `skipOnOneAcceptOnOtherLeavesTodo`
  - `pushFailureKeepsPendingAndRetries`
  - `repeatedSyncIsIdempotent`(연속 세 번 → 서버 변경 번호 변화 없음)
  - `editDuringPushStaysPending`(push 호출 훅 안에서 같은 레코드를 수정 → 다음 동기화에서 올라감)
  - `deleteDuringPushStaysPending`(push 호출 훅 안에서 같은 레코드를 삭제 → 다음 동기화에서 삭제가 올라감)
  - `pullResumesFromLastCommittedSeqAfterFailure`(5개를 limit 2로, 둘째 쪽 뒤 실패 → 다음 동기화 후 5개 모두 존재)
  - `pushSplitsIntoBatches`(미전송 1200개, batchSize 500 → push 3회)
  - `concurrentSyncNowRunsOnce`
- [ ] **Step 2~4:** 실패 확인 → 구현 → `swift test` 통과.

### Task C5: 서버 통신과 토큰

(2026-12-01 결정으로 대체됨: docs/superpowers/plans/2026-12-01-remove-login.md)

**Files:**

- Create: `Sources/ThinkTodoCore/Network/{HTTPTransport,AuthClient,TokenStore,HTTPSyncAPI}.swift`
- Test: `Tests/ThinkTodoCoreTests/{AuthClientTests,HTTPSyncAPITests}.swift`

**Interfaces (Produces):**

```swift
public protocol HTTPTransport: Sendable { func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) }
public struct Tokens: Codable, Equatable, Sendable { public let accessToken: String; public let refreshToken: String; public let accessExpiresAt: Date }
public protocol TokenStore: Sendable { func load() async -> Tokens?; func save(_ tokens: Tokens?) async }
public actor AuthClient {
  public init(baseURL: URL, transport: HTTPTransport, tokens: TokenStore)
  public func login(username: String, password: String) async throws
  public func logout() async
  public var isLoggedIn: Bool { get async }
  func authorized(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)  // 401이면 리프레시 1회 후 재시도
}
public struct HTTPSyncAPI: SyncAPI { public init(baseURL: URL, auth: AuthClient) }
public enum APIError: Error, Equatable { case unauthorized, offline, server(status: Int) }
```

- 키체인 구현 `KeychainTokenStore`는 앱 타깃(Task A1)에 둔다. 여기서는 프로토콜과 메모리 구현만.

- [ ] **Step 1:** 테스트 작성(가짜 `HTTPTransport`로 요청을 기록)
  - `loginStoresTokens` · `loginFailureThrowsUnauthorized`
  - `refreshesOnceOn401ThenRetries` — 첫 응답 401 → `/auth/refresh` 1회 → 같은 요청 재전송, 새 토큰 저장
  - `refreshFailureClearsTokensAndThrowsUnauthorized`
  - `concurrentRequestsShareOneRefresh`
  - `pushSendsContractJSON`(요청 본문을 디코드해 네 키 모두 존재, 경로 `/api/v1/sync/push`) · `pullBuildsQuery`(`since=7&limit=500`) · `networkErrorMapsToOffline`
- [ ] **Step 2~4:** 실패 확인 → 구현 → `swift test` 통과.
- [ ] **Step 5:** 코어 묶음 전체 리뷰(`opus-reviewer`) → 수정 → 재확인 → 총괄 커밋.

---

## 앱 (`app/`)

XcodeGen의 `app/project.yml`에서 프로젝트를 만든다(`.xcodeproj`는 커밋하지 않는다). 타깃: `ThinkTodo`(iOS·macOS 멀티플랫폼 앱), `ThinkTodoWidget`(위젯 확장). 번들 id `com.thinkmuk.thinktodo`, 앱 그룹 `group.com.thinkmuk.thinktodo`. 화면 로직은 `@Observable` 뷰 모델이 `TodoService`를 부른다.

빌드 확인 명령(모든 앱 작업의 마지막 단계):

```bash
cd app && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -scheme ThinkTodo -destination 'platform=macOS' build 2>&1 | tail -30
```

```bash
cd app && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -scheme ThinkTodo -destination 'generic/platform=iOS Simulator' build 2>&1 | tail -30
```

둘 다 `BUILD SUCCEEDED`. 화면 확인은 서브에이전트가 시뮬레이터와 macOS 창에서 직접 조작해 통과/실패와 관찰값만 보고한다.

### Task A1: 프로젝트와 앱 골격

**Files:** Create `app/project.yml`, `app/ThinkTodo/{ThinkTodoApp,AppEnvironment,DesignTokens,KeychainTokenStore,SharedStoreLocation}.swift`, `app/ThinkTodo/ThinkTodo.entitlements`, `app/ThinkTodo/Views/RootView.swift` (2026-12-01 결정으로 대체됨: docs/superpowers/plans/2026-12-01-remove-login.md)

**Interfaces (Produces):** `AppEnvironment`(`store: SwiftDataStore`, `service: TodoService`, `auth: AuthClient`, `sync: SyncEngine`, `serverURL: URL?`를 조립, `@Observable`). `SharedStoreLocation.url`은 앱 그룹 컨테이너 안의 저장소 파일 경로(위젯도 같은 값을 쓴다). 서버 주소는 `UserDefaults`(앱 그룹)의 `serverURL`. (2026-12-01 결정으로 대체됨: docs/superpowers/plans/2026-12-01-remove-login.md)

- [ ] **Step 1:** `project.yml` 작성 → `xcodegen generate` → 두 빌드 명령 통과.
- [ ] **Step 2:** 앱을 실행하면 빈 하루 화면이 뜬다(시뮬레이터, macOS 각각 확인).

### Task A2: 하루 화면

**Files:** Create `app/ThinkTodo/Day/{DayViewModel,DayView,TodoRow,CandidateRow,TodoDetailView,AddTodoField}.swift` · Test `app/ThinkTodoTests/DayViewModelTests.swift`

- 날짜 이동(어제·오늘·내일), 카테고리별 묶음, 할 일 추가·완료 체크·삭제·순서 변경, 상세 화면(제목·카테고리·하단 메모), 루틴 후보 줄의 "한다 / 건너뛴다".
- [ ] **Step 1:** `DayViewModelTests` — `loadShowsGroupsAndCandidates` · `toggleUpdatesSnapshotImmediately` · `acceptMovesCandidateIntoTodos` · `changingDateReloads` (메모리 저장소 사용).
- [ ] **Step 2~3:** 구현 → `xcodebuild test -scheme ThinkTodo -destination 'platform=macOS'` 통과.
- [ ] **Step 4:** 화면 확인: 할 일 추가 → 체크 → 메모 입력 → 앱 재실행 후 그대로 남아 있음.

### Task A3: 달력, 미루기, 카테고리·루틴 관리

**Files:** Create `app/ThinkTodo/Calendar/{MonthViewModel,MonthView}.swift`, `app/ThinkTodo/Day/PostponeMenu.swift`, `app/ThinkTodo/Manage/{CategoryListView,CategoryEditView,RoutineListView,RoutineEditView,ManageViewModel}.swift` · Test `app/ThinkTodoTests/{MonthViewModelTests,ManageViewModelTests}.swift`

- 월 달력: 날짜마다 완료/전체 표시, 누르면 그날로 이동. 미루기: "내일로", "날짜 고르기". 루틴 편집: 제목·메모·카테고리·요일(기본 매일)·시작일(기본 오늘)·켜기/끄기.
- [ ] **Step 1:** 테스트 — `monthShowsDoneOverTotalPerDay` · `monthIgnoresCandidates` · `newRoutineDefaultsToEverydayStartingToday` · `emptyWeekdaysCannotBeSaved` · `deletingCategoryMovesTodosToUncategorized`.
- [ ] **Step 2~4:** 구현 → 테스트 통과 → 화면 확인(루틴 등록 → 오늘 후보로 뜸 → 건너뜀 → 내일 날짜에 다시 뜸).

### Task A4: 로그인, 설정, 동기화 시점

(2026-12-01 결정으로 대체됨: docs/superpowers/plans/2026-12-01-remove-login.md)

**Files:** Create `app/ThinkTodo/Settings/{SettingsView,LoginView,SettingsViewModel}.swift`, `app/ThinkTodo/Sync/SyncScheduler.swift` · Test `app/ThinkTodoTests/SyncSchedulerTests.swift`

**Interfaces (Produces):** `SyncScheduler`(`@MainActor`): `appBecameActive()`, `localChangeHappened()`(2초 모아서 1회), 사용 중 60초마다 1회. 결과가 `unauthorized`면 로그인 화면을 띄운다. 로그인하지 않아도 앱은 로컬로 완전히 동작한다.

- [ ] **Step 1:** 테스트 — `burstOfLocalChangesTriggersOneSync`(가짜 시계) · `unauthorizedOutcomeRequestsLogin` · `offlineOutcomeIsSilent`.
- [ ] **Step 2~4:** 구현 → 테스트 통과 → 로컬 Compose 서버에 로그인해 macOS와 시뮬레이터 사이에 할 일이 오가는지 확인.
- [ ] **Step 5:** 앱 묶음 전체 리뷰(`opus-reviewer`) → 수정 → 재확인 → 총괄 커밋.

### Task A5: 위젯

**Files:** Create `app/ThinkTodoWidget/{ThinkTodoWidgetBundle,TodayWidget,TodayEntry,ToggleTodoIntent}.swift`, `app/ThinkTodoWidget/ThinkTodoWidget.entitlements` · Modify `app/project.yml`

- 오늘 할 일만 보여준다(후보·브리핑 없음). 크기는 소형·중형. `ToggleTodoIntent`는 공유 저장소에 `TodoService.toggleDone`을 부르고 타임라인을 새로 고친다. 앱은 로컬 변경 때마다 `WidgetCenter.shared.reloadAllTimelines()`를 부른다. 위젯에서 체크한 변경은 미전송으로 남아 앱이 다음에 앞으로 올 때 올라간다.
- [ ] **Step 1:** 구현 → 두 빌드 통과.
- [ ] **Step 2:** 화면 확인: 위젯에서 체크 → 앱을 열면 체크돼 있음 → 동기화 후 다른 기기에도 반영.

### Task A6: 아침 알림

**Files:** Create `app/ThinkTodo/Notifications/{DailySummaryPlanner,NotificationScheduler}.swift` · Modify `SettingsView.swift` · Test `app/ThinkTodoTests/DailySummaryPlannerTests.swift`

**Interfaces (Produces):** `DailySummaryPlanner.plan(from today: CalendarDate, days: Int = 7, time: (hour: Int, minute: Int), summaries: [CalendarDate: (done: Int, total: Int)], titles: [CalendarDate: [String]]) -> [PlannedNotification]`. 앞으로 7일 치를 날짜별 로컬 알림으로 예약하고, 로컬 변경·앱 실행 때마다 다시 계산한다(앱을 며칠 안 열어도 알림은 온다).

- 본문: 남은 할 일이 있으면 `오늘 할 일 {n}개: {제목1}, {제목2} 외 {k}개`, 없으면 그날은 알림 없음. 기본 시각 08:00, 설정에서 변경·끄기.
- [ ] **Step 1:** 테스트 — `skipsDaysWithNoRemainingTodos` · `bodyListsFirstTwoTitlesAndRemainder` · `excludesDoneAndCandidates` · `plansSevenDays`.
- [ ] **Step 2~4:** 구현 → 테스트 통과 → 시뮬레이터에서 1분 뒤 시각으로 맞춰 알림 도착 확인.

---

## 기록 이전 (`tools/todomate/`)

### Task M1: 선례 조사 (`opus-reviewer`)

**Files:** Create `docs/todomate-firestore.md`

- [ ] **Step 1:** `son-daehyeon/todomate-mcp`와 `wwwcomcomcomcom/todobuddy` PR #4의 코드를 읽고 정리한다: 로그인 방식(Firebase Auth REST 여부, 필요한 프로젝트 키), 목표·할 일 컬렉션 경로, 문서 필드와 예시, 날짜·완료·반복·메모 필드의 표현, 요청 한도. **코드에서 확인한 것과 추정을 구분해 적는다.** 선례로 확인이 안 되는 것은 "미확인"으로 남기고 총괄에게 보고한다.

### Task M2: 추출 (사용자가 실행)

**Files:** Create `tools/todomate/extract.py`, `tools/todomate/README.md` · Test `tools/todomate/tests/test_extract.py`

- 표준 라이브러리만 쓴다. 이메일은 인자, 비밀번호는 `getpass`로 입력받고 어디에도 쓰지 않는다. 결과는 `tools/todomate/raw/{컬렉션}.json`(원본 그대로, git 제외).
- [ ] **Step 1:** 테스트 — `test_pagination_collects_all_pages`(가짜 HTTP 응답) · `test_password_never_written`(출력 폴더와 로그에 비밀번호 문자열 없음) · `test_raw_documents_saved_unmodified`.
- [ ] **Step 2~3:** 구현 → `python3 -m unittest discover tools/todomate/tests` 통과.
- [ ] **Step 4:** **사용자가 직접 실행**하고 문서 개수만 알려준다. 실패하면 오류 메시지로 M1 문서를 고친다.

### Task M3: 변환과 적재

**Files:** Create `tools/todomate/{transform.py,load.py,uuid5.py}` · Test `tools/todomate/tests/{test_transform.py,test_load.py}`

- 목표 → Category, 날짜 있는 할 일 → Todo. 반복 설정은 옮기지 않는다. id는 `uuid5(계약 네임스페이스, "todomate:{원본 문서 id}")`로 만들어 다시 실행해도 같은 레코드가 된다. `createdAt`·`updatedAt`은 원본에 있으면 그 값, 없으면 그 할 일 날짜의 00:00 UTC. 적재는 `/auth/login` 후 `/sync/push`를 500개씩. (2026-12-01 결정으로 대체됨: docs/superpowers/plans/2026-12-01-remove-login.md)
- 계약에 맞게 다듬는다(형식 오류 하나가 묶음 전체를 400으로 만든다): 제목은 200자, 카테고리 이름은 50자로 자르고 빈 제목은 `(제목 없음)`, 색은 `#RRGGBB` 대문자(바꿀 수 없으면 `#F2C94C`), 완료인데 완료 시각이 없으면 `doneAt = updatedAt`. 다듬은 건수는 변환 보고서에 적는다. 테스트 `test_output_satisfies_contract_constraints`(긴 제목·빈 제목·소문자 색·완료 시각 없는 완료 항목).
- [ ] **Step 1:** 테스트 — `test_uuid5_matches_contract_vectors` · `test_goal_becomes_category` · `test_dated_todo_becomes_todo` · `test_recurring_setting_not_converted_to_routine` · `test_unmapped_fields_reported`(변환 보고서에 필드 이름과 건수) · `test_load_is_idempotent`(가짜 서버에 두 번 적재 → 레코드 수 동일) · `test_load_batches_by_500`.
- [ ] **Step 2~3:** 구현 → 테스트 통과.
- [ ] **Step 4:** 로컬 Compose 서버에 적재 → 앱에서 pull → 과거 날짜 세 곳을 골라 todo mate 화면과 눈으로 대조(사용자).

---

## 끝단 검증

### Task E1: 실제 서버로 두 기기 시나리오

- [ ] **Step 1:** 로컬 Compose 서버 + macOS 앱 + iOS 시뮬레이터로 설계 문서 13장의 시나리오를 실제로 재현한다: 오프라인에서 만든 항목이 나중에 올라감 / 같은 항목을 양쪽에서 고치면 늦은 쪽이 남음 / 지운 항목이 되살아나지 않음 / 같은 루틴을 양쪽에서 "한다" → 하나 / 지운 루틴 할 일이 늦은 "한다"로 되살아나지 않음 / 건너뜀 vs "한다" → 할 일로 남음.
- [ ] **Step 2:** 서버를 끈 상태에서 앱이 평소대로 열리고 쓰이는지, 다시 켜면 밀린 변경이 올라가는지 확인.
- [ ] **Step 3:** 총괄이 전체 테스트를 직접 다시 돌린다: `./mvnw -q test`, `swift test`, `xcodebuild test`, `python3 -m unittest`. 결과를 ledger에 적는다.

### Task E2: 실사용 시작

- [ ] **Step 1:** S4의 배포를 마치고 앱의 서버 주소를 운영 주소로 바꾼다.
- [ ] **Step 2:** 실제 iPhone에 설치(사용자 Apple 계정 필요), M3를 운영 서버에 적재.
- [ ] **Step 3:** 일주일 사용 후 `thoughts.md`의 "달라진 것"을 실제 결과로 채운다.
