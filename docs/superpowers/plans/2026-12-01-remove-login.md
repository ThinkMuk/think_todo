# 로그인 제거: 서버 키 하나로 요청 확인 (2026-12-01)

로그인(사용자 이름·비밀번호, JWT, refresh 토큰)을 걷어내고, 서버 환경 변수의 키 하나를 `Authorization: Bearer <키>`로 확인한다.
브랜치 `claude/remove-login-343dc1`. 순서: 서버 → 코어 → 앱 → 도구 → 문서. 단계마다 커밋.

## 읽고 확인한 사실

- 서버 스키마(`V1__init.sql`)에 사용자 테이블과 `user_id` 컬럼은 **없다**. 처음부터 1인용이라 레코드에 소유자가 없다. 그래서 "단일 사용자 행을 어떻게 만드나"는 할 일이 없다. push/pull 본문도 그대로다.
- `refresh_tokens` 테이블만 인증 전용이다.
- 위젯(`app/ThinkTodoWidget/*`)은 서버·키체인·토큰에 닿지 않는다. 범위 밖.
- 요청 제한은 Caddy의 `rate_limit`이 `/api/v1/auth/*`에만 걸려 있다. 이 경로가 사라지면 틀린 키 반복을 막는 것이 없다.
- `APIError.unauthorized`, `SyncEngine.Outcome.unauthorized`는 `Day/*`, `Calendar/*`, `Manage/*`에서 쓰지 않는다.
- `app/project.yml`은 폴더 글롭이라 파일 추가·삭제에 고칠 것이 없다.
- `server/.env.example`은 훅이 읽기를 막아 내용을 확인하지 못했다. 고치지 않고 후속 과제로 넘긴다.

## 정한 것과 이유

| 항목               | 선택                                                                                           | 이유                                                                                                                                                                                                                    |
| ------------------ | ---------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 환경 변수 이름     | `APP_API_KEY` → `app.auth.api-key`                                                             | 기존 `APP_*` 접두와 맞춘다                                                                                                                                                                                              |
| 키 형식            | 32자 이상, 보이는 ASCII(0x21~0x7E)만. 비었거나 짧거나 공백·개행이 있으면 기동 실패             | HTTP 헤더에 그대로 실리는 값이다. 조용히 다듬으면 앱에 붙여 넣은 값과 어긋난다. 예외 메시지에 값은 넣지 않는다                                                                                                          |
| 비교               | 받은 값과 키를 각각 SHA-256 한 뒤 `MessageDigest.isEqual`                                      | 길이가 달라도 같은 길이를 비교하므로 길이가 새지 않는다                                                                                                                                                                 |
| 401                | 헤더 없음·스킴 틀림·키 틀림 모두 본문 없는 같은 401                                            | 키의 유무·길이를 흘리지 않는다                                                                                                                                                                                          |
| `refresh_tokens`   | `V2__drop_refresh_tokens.sql`로 지운다                                                         | 읽는 코드가 없어지고, 운영 서버가 아직 없어 잃을 데이터가 없다. 남겨 두면 백업·스키마에 쓰지 않는 인증 흔적이 남는다                                                                                                    |
| 요청 제한          | Caddy `rate_limit`을 `/api/*`(health 제외)로 옮기고 IP당 1분 120회                             | 키는 무작위 32자 이상이라 대입은 성립하지 않는다. 제한은 소음과 부하를 줄이는 용도다. 정상 최대치는 받은 위치를 0으로 되돌린 뒤 전체 pull(약 4천 건 = 9회)과 적재 8회라 120에 닿지 않는다. 앱 수준 카운터는 넣지 않는다 |
| 키 거절 뒤 앱 동작 | 자동 동기화를 멈춘다. 풀리는 조건은 키 저장, 주소 저장, "연결 확인" 성공, 수동 "지금 동기화"   | 틀린 키로 계속 두드리면 요청 제한에 스스로 걸린다                                                                                                                                                                       |
| "연결 확인"        | health(닿는가) → 키가 있으면 `pull?since=0&limit=1`(키가 맞는가)                               | health는 키를 보지 않아서 그것만으로는 키를 확인할 수 없다                                                                                                                                                              |
| 키체인             | service는 그대로, account `api-key`. 옛 `tokens` 항목은 건드리지 않는다                        | 운영 기기가 없었다. 개발 기기에 남는 옛 항목은 읽는 코드가 없다                                                                                                                                                         |
| 커밋               | 코어 커밋 시점에는 앱 타깃이 컴파일되지 않는다(코어 `swift test`는 통과). 커밋 메시지에 적는다 | 단계별 커밋 요구를 지키면서 사실을 남긴다                                                                                                                                                                               |

## 1. 서버

- 삭제: `auth/{AuthController,AuthService,TokenService,RefreshTokenRepository,AuthProperties}.java`, `AuthControllerTest`, `AuthPropertiesTest`.
- 추가 `auth/ApiKeyProperties.java`: `@ConfigurationProperties("app.auth") record ApiKeyProperties(String apiKey)`. 생성자에서 위 형식 검사, `toString`은 값을 가린다.
- 추가 `auth/ApiKeyAuthenticationFilter.java`(`OncePerRequestFilter`): `Authorization`이 `Bearer `(대소문자 무시)로 시작하고 해시가 같으면 인증 객체를 넣는다. 아니면 아무것도 하지 않는다. 경로는 판단하지 않는다.
- `SecurityConfig`: `requestMatchers("/api/v1/health").permitAll()`, `anyRequest().authenticated()`, 상태 없음, `HttpStatusEntryPoint(401)`, 필터 등록. 기본 사용자 자동 구성("Using generated security password")이 뜨지 않게 한다.
- `pom.xml`: oauth2 resource server 스타터 → security 스타터. bcrypt·JWT 의존이 남지 않게.
- `application.yml`: `app.auth.api-key: ${APP_API_KEY}`. `compose.yaml`, `compose.prod.yaml`, `prod.env.example`: 세 변수 → `APP_API_KEY`.
- `V2__drop_refresh_tokens.sql`.
- `Caddyfile`: zone `api`.
- 테스트: `IntegrationTestBase`에 가짜 `TEST_API_KEY`와 `bearer()` 헬퍼. `ApiKeyAuthTest`:
  `correctKeyIsAccepted` · `missingHeaderReturns401` · `wrongKeyReturns401` · `wrongSchemeReturns401` · `keyPrefixOrLongerKeyReturns401` · `all401ResponsesAreIdentical`(상태·본문·헤더) · `healthNeedsNoKey` · `unknownPathWithoutKeyReturns401` · `removedAuthEndpointsAreGone`.
  `ApiKeyPropertiesTest`: `rejectsMissingKey` · `rejectsShortKey` · `rejectsWhitespace` · `failureMessageDoesNotContainTheKey` · `toStringMasksTheKey`.
  `SchemaTest`: `refresh_tokens`가 없음을 확인.

## 2. 코어 (`app/Packages/ThinkTodoCore`)

- 삭제: `Network/AuthClient.swift`, `Network/TokenStore.swift`, `AuthClientTests.swift`, `FakeTransport`의 토큰 회전 부분.
- 추가 `Network/APIKeyStore.swift`: `protocol APIKeyStore: Sendable { func load() async -> String?; func save(_ key: String?) async }`, `InMemoryAPIKeyStore`.
- `HTTPSyncAPI.init(baseURL: URL, apiKey: String, transport: HTTPTransport)`. 모든 요청에 헤더를 붙인다. 401 → `APIError.unauthorized`(뜻: 키가 거절됨). 재시도 없음.
- 추가 `Network/ConnectionCheck.swift`: `enum ConnectionCheckResult { ok, reachableWithoutKey, keyRejected, unreachable, serverError(status: Int) }`, `func checkConnection(baseURL:apiKey:transport:) async -> ConnectionCheckResult`.
- 테스트: `HTTPSyncAPITests` — `sendsTheKeyAsBearerHeader` · `unauthorizedIsThrownWithoutRetry`(요청 1회) · 기존 push/pull 테스트 유지. `ConnectionCheckTests` — 다섯 결과 각각.
- `SyncEngine`은 고치지 않는다(받은 위치 초기화와 세대 검사 그대로).

## 3. 앱

- 삭제: `Settings/LoginView.swift`, `RootView`의 로그인 시트.
- `KeychainTokenStore.swift` → `KeychainAPIKeyStore.swift`(`APIKeyStore`).
- `AppEnvironment`: `init(mode:defaults:transport:keyStore:)`. `sync`는 주소와 키가 둘 다 있을 때만 조립. `setServerURL(_:)`, `setAPIKey(_:)`: 값이 실제로 바뀌면 저장 → 옛 엔진의 `resetPullPosition()` → 재조립. 같은 값이면 아무것도 하지 않는다. `auth`, `logout()` 제거. 키는 앞뒤 공백을 떼고 저장, 빈 문자열은 삭제.
- `SyncScheduler`: `SyncConnection`은 `run()`만. `loginRequested`·`dismissLoginRequest`·`didLogIn`·`logout` 제거. `keyRejected: Bool` 추가. `.unauthorized`이고 세대가 같으면 `keyRejected = true`. 그 동안 자동 트리거는 요청을 보내지 않는다. `connectionDidChange()`(옛 `serverDidChange`): 세대를 올리고 `keyRejected`를 풀고 동기화. `syncNow()`(수동)는 거절 상태여도 한 번 보낸다.
- `SettingsViewModel`/`SettingsView`: 서버 섹션에 주소, 키(`SecureField`), "저장", "연결 확인"과 결과 문구. "계정" 섹션 제거. "동기화" 섹션의 기존 문제 표시 자리에 "서버가 키를 거절했습니다" 표시.
- `ThinkTodoApp.swift`: 환경 조립 줄만.
- 테스트(옛 로그아웃·로그인 테스트를 옮긴다):
  - `AppEnvironmentTests`: `changingTheKeyResetsThePullPositionAndKeepsLocalData` · `savingTheSameKeyKeepsThePullPosition` · `changingTheServerResetsThePullPosition` · `savingTheSameServerKeepsThePullPosition` · `aPullStillInFlightWhenTheKeyChangesCannotMoveThePullPosition`(8a3d89b·770bbbc의 틈) · `withoutAKeyThereIsNoSync` · `clearingTheKeyStopsSync`.
  - `SyncSchedulerTests`: `rejectedKeyStopsAutomaticSync` · `rejectedKeyIsShownNotAsked`(시트 상태 없음) · `changingTheConnectionClearsTheRejection` · `aRejectionFromBeforeTheKeyChangeIsIgnored`(세대) · `manualSyncRunsEvenWhenRejected` · 거절 알림(`hasRejectedChanges`) 유지 테스트.
  - `SettingsViewModelTests`: `savingTheKeyGoesThroughTheScheduler` · `connectionCheckDistinguishesUnreachableRejectedAndOk` · `theKeyIsNeverPutInAMessage`.
  - 테스트는 `InMemoryAPIKeyStore`만 쓴다(실제 키체인 금지).

## 4. 적재 도구

- `load.py`: `--username` 제거. `getpass("서버 키: ")`. `Session(base, key)`, 모든 push에 헤더. 401 → 재시도 없이 종료 코드 5. `redact`는 키를 가린다. 로그인 함수 삭제.
- `tests/test_load.py`: 로그인 관련 테스트를 키 기준으로 옮기고 `test_key_never_appears_in_output`, `test_401_is_not_retried` 고정.
- `README.md`: 서버 쪽 설명만 고친다. todo mate 쪽 로그인 토큰 설명(1단계 받기)은 다른 이야기라 그대로 둔다.

## 5. 문서

- `docs/sync-contract.md`: 인증 절(로그인·갱신 삭제, 키 규칙), 6장 5번.
- `docs/deploy.md`: 3장(키는 `openssl rand -base64 48` 명령으로만 안내), 키 바꾸는 절차, 8·9장, 10장(요청 제한).
- `docs/superpowers/plans/2026-11-30-think-todo-stage1.md`: S1(환경 변수)·S2·C5·A1·A4의 달라진 줄에 "2026-12-01 결정으로 대체됨" 표시.

## 확인

- 서버 `./mvnw test`, 코어 `swift test`, 앱 macOS 테스트, iOS 시뮬레이터 빌드(iPhone 17 Pro), `tools/todomate` 테스트.
- 로컬 Compose: 임시 키를 프로세스 환경으로만 넘겨 맞는 키 200, 틀린 키·키 없음 401, health 200. 키는 출력하지 않는다.
- `login|password|refresh|jwt` 검색으로 남은 것 점검.
- `opus-reviewer` 보안 리뷰 1회 → 수정 → Sonnet 재확인.
