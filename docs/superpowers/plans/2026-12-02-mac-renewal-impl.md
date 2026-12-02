# 맥 화면 리뉴얼 2단계 구현 계획

- 설계 정본: `docs/superpowers/specs/2026-12-02-mac-renewal-design.md` (아래 "설계 N절"은 이 문서)
- 조사: `docs/superpowers/specs/2026-12-02-mac-renewal-research.md`
- 스케치: `docs/sketches/2026-12-02-mac-renewal/` (`wide.png`, `wide-sel.png`, `compact.png`, `compact-jobs.png`, `parts-*.png`)
- 브랜치: `claude/mac-renewal-impl-57d42e` (시작 `1845296`). 시작할 때 코어 261개, 맥 522개 통과.
- 이 파일은 진행 기록도 겸한다. 작업이 끝나면 체크하고 커밋 해시를 적는다.

## 열린 질문 (사용자 결정이 필요한 것)

없다. 아래는 모두 합리적으로 정하고 진행한다.

## 내 판단 (설계가 비어 있거나 코드와 어긋난 곳)

1. **한 주 띠의 자리.** 설계 3절은 "맨 위 줄의 한 주 띠"라고 하지만 실제 `WeekStrip`과 주 머리(`‹ 오늘 ›` 주 이동)는 `MacBoardPanel` 안에 있다. 패널의 주 머리와 띠를 통째로 없애고, 패널을 칸 사이 12인 칸들의 줄로 다시 짠다. `MacTopBar`는 그대로다.
2. **칸의 모양.** 지금은 surface 패널 하나를 구분선으로 나눈다. 새 배치는 칸마다 따로 선 상자(surface 바탕, line 테두리, 모서리 14)이고 칸 사이가 12다(스케치 `wide.png`). 읽을거리 칸은 상자 없이 카드 셋이 각각 상자다.
3. **매일메일 그날 번호.** 파일 번호 N을 직접 만들지 않고, 해석한 목차 배열의 **차례**로 고른다(`(날 수) mod 질문 수`번째 항목). 번호가 비어 있어도 없는 파일을 가리키지 않는다. 설계의 "+1"은 1부터 세는 차례와 같은 뜻이다.
4. **매일메일 frontend 목차.** 형식을 확인하지 못했다. 줄에서 마크다운 링크 `[제목](…/(be|fe)-N.md)` 꼴을 찾아 해석한다(글머리표 종류·경로 앞부분은 가리지 않는다).
5. **사람인 키 모델.** `SettingsViewModel`에 필드를 더하지 않고 작은 `SaraminKeyModel`을 따로 두어 `SettingsViewModel.saramin`(맥만)으로 건다. 서버 키 흐름(저장·동기화)과 섞이지 않게 하려는 것이다.
6. **테스트·가짜 주입 자리.** 맥 테스트는 실제 앱을 호스트로 띄운다(`AppEnvironment.Mode.detected()`가 `.test`를 고른다). 그래서 `AppEnvironment`가 피드 의존성(`FeedDependencies`: fetcher, 사람인 키 저장소, 캐시 폴더)을 들고, `.test`·`.isolated`에서는 **항상 거절하는 fetcher**, `InMemoryAPIKeyStore`, 임시 폴더를 쓴다. 실제 `URLSession`과 실제 Keychain은 `.persistent`에서만 만든다(`.inMemory`는 URLSession fetcher + 메모리 키 + 임시 폴더).
7. **URL 열기.** 뷰는 `@Environment(\.openURL)`만 쓴다. `AXBoard`와 렌더 테스트는 `openURL`을 기록하는 가짜로 덮어, 테스트가 브라우저를 열지 않는다.
8. **`MonthView` 날짜 버튼의 `.accessibilityElement(children: .ignore)`.** 맥에서 AXPress가 먹는지 테스트로 먼저 본다. 안 먹으면 `#if os(macOS)` 분기에서만 고친다(iOS는 그대로).
9. **D-일 글.** 오늘 마감 "D-day", 지난 것은 "마감", 그 밖은 "D-3". 날 수는 한국 시간 달력 날짜 차이로 센다.
10. **지난 시간 글.** 1분 미만 "방금", "N분 전", "N시간 전", "N일 전".
11. **FeedFetching 구현.** 기존 `URLSessionTransport`(리다이렉트 거부, 서버용)를 쓰지 않고 `URLSessionFeedFetcher`를 따로 둔다(ephemeral 세션, 제한 시간 15초, 캐시 정책 `reloadIgnoringLocalCacheData`). HTTP 상태를 보지 않고 본문을 돌려주며, 해석 실패가 곧 "실패"다.
12. **자동 새로 고침 계기.** `MacRoot`의 `.task`(앱 켤 때)와 `NSApplication.didBecomeActiveNotification`(앞으로 올 때). 타이머는 없다.

## 실제 사람인 키로 확인 필요 (설계 7.5절)

`job_mid_cd` 이름, IT 상위 코드 2, 하루 500의 단위와 초기화 시각, 에러 본문 모양과 HTTP 상태, `Accept`로 JSON이 오는지, 14일치가 100건에 담기는지, `stock=kospi+kosdaq` 표기. 해석은 너그럽게 한다(숫자·문자열 timestamp 모두, `code`는 최상위와 `result` 아래 모두, 숫자·문자열 모두).

## 지킬 것 (요약)

- 테스트는 네트워크·실제 Keychain에 닿지 않는다. 고정 자료는 같은 형식으로 지어낸 것만.
- 키 값은 Keychain에만. 로그·캐시·오류 글·UserDefaults에 넣지 않는다. 테스트 키는 `"test-key"`.
- 자소설닷컴에는 요청하지 않는다(브라우저로 여는 링크만). 새 패키지 없음. 맥 앱 실행 없음.
- iOS 화면·동작 불변. 새 뷰는 `#if os(macOS)`.
- 버튼에 `.accessibilityElement(children: .ignore)`를 쓰지 않는다.
- 커밋 메시지는 기존 꼴(한국어, `feat(app): …`), `Co-Authored-By` 없음.

## 작업

### (a) 코어 순수 함수 — `Packages/ThinkTodoCore/Sources/ThinkTodoCore/Feeds/`

- [x] `FeedFetching.swift`
  - `public protocol FeedFetching: Sendable { func data(for request: URLRequest) async throws -> Data }`
  - `extension FeedFetching { public func data(from url: URL) async throws -> Data }`
  - `public struct FeedItem: Codable, Equatable, Sendable, Identifiable { id: String, title: String, url: URL, score: Int?, comments: Int?, publishedAt: Date? }`
- [x] `FeedText.swift`
  - `FeedLink.openable(_ url: URL?) -> URL?` (`http`/`https`만)
  - `FeedText.ago(_ date: Date, now: Date) -> String`
  - `FeedText.meta(_ item: FeedItem, now: Date) -> String` ("점수 · 댓글 수 · 지난 시간" 또는 "지난 시간"; 설계 6절 표기)
- [x] `HackerNewsFeed.swift`
  - `static let topStoriesURL`, `static func itemURL(id: Int) -> URL`, `static func discussionURL(id: Int) -> URL`
  - `static func parseTopStories(_ data: Data, limit: Int = 10) throws -> [Int]`
  - `static func parseItem(_ data: Data) -> FeedItem?` (`type == "story"`, 제목 없음·`null`·삭제된 글은 nil, `url` 없거나 http(s)가 아니면 HN 글 페이지)
- [x] `GeekNewsFeed.swift`
  - `static let feedURL`, `static func parse(_ data: Data, limit: Int = 10) throws -> [FeedItem]` (Foundation `XMLParser`, `<entry>`의 title(CDATA)·id·published/updated, 연 주소는 `id`가 `https://news.hada.io/topic?id=N` 꼴일 때만)
- [x] `MaeilMail.swift`
  - `enum MaeilTrack: String, Codable, CaseIterable, Sendable { backend, frontend }` + `tocURL`, `contentURL(number:)`, `sourcePageURL(number:)`(github.com blob), `label`("백엔드"/"프론트엔드")
  - `struct MaeilQuestion: Codable, Equatable, Sendable { number: Int, title: String }`
  - `MaeilMail.parseTOC(_ text: String, track: MaeilTrack) -> [MaeilQuestion]`
  - `MaeilMail.todaysQuestion(in: [MaeilQuestion], on: CalendarDate) -> MaeilQuestion?` (기준일 2026-01-01, 음수도 안전하게)
  - `enum MaeilBlock: Codable, Equatable, Sendable { heading(level: Int, text: String), paragraph(String), list(ordered: Bool, items: [String]), code(String) }`
  - `MaeilMail.parseBody(_ markdown: String) -> [MaeilBlock]` (머리글·문단·목록·코드 블록만. 그 밖(표, 그림, HTML)은 버리거나 문단 글로. 인라인 `**`, `` ` ``, 링크 문법은 글자만 남긴다)
- [x] `SaraminJobs.swift`
  - `struct JobPosting: Codable, Equatable, Sendable, Identifiable { id, company, title, jobCode: String?, experience: String?, opensAt: Date, closing: JobClosing, url: URL }`
  - `enum JobClosing: Codable, Equatable, Sendable { case date(Date), onHire, always, anytime }`
  - `enum SaraminError: Error, Equatable, Sendable { noKey, badKey, quotaExceeded, failed }`
  - `SaraminAPI.endpoint`, `SaraminAPI.request(accessKey: String, now: Date, count: Int = 100) -> URLRequest` (설계 7절 인자 그대로, `percentEncodedQuery`를 직접 짜서 `stock=kospi+kosdaq`의 `+`를 그대로 둔다, `published_min`은 14일 전 0시 KST)
  - `SaraminAPI.parse(_ data: Data) throws(SaraminError) -> [JobPosting]` (본문 `code` 먼저, `jobs.job[]`, 필드가 모자란 공고는 건너뜀)
  - `JobBoard.recent(_ postings: [JobPosting], now: Date) -> [JobGroup]` (`JobGroup { label: "오늘 시작"|"어제"|"그제", postings }`, KST, 빈 묶음은 뺌, 묶음 안은 시작 시각 최신순)
  - `JobText.closing(_ closing: JobClosing, now: Date) -> String`
- [x] 테스트(`Tests/ThinkTodoCoreTests/`): `HackerNewsFeedTests`, `GeekNewsFeedTests`, `FeedTextTests`, `MaeilMailTests`, `SaraminJobsTests`. 사람인: `percentEncodedQuery` 문자열 단언, 숫자·문자열 timestamp, `code` 두 자리, close-type 1~4, KST 자정 경계, 기기 시간대와 무관.

### (b) fetcher·상태 모델·캐시 — `ThinkTodo/Feeds/` (맥·iOS 공용 로직, 뷰 없음)

- [ ] `URLSessionFeedFetcher`(실제), `RefusingFeedFetcher`(항상 `FeedFetchRefused` 던짐)
- [ ] `FeedCache`: `init(directory: URL)`, `load<T: Decodable>(_ name: String) -> (value: T, savedAt: Date)?`, `save<T: Encodable>(_ value: T, as name: String, at: Date)`. 파일 이름은 고정 문자열(`hackernews.json`, `geeknews.json`, `maeil-backend-toc.json`, `maeil-backend-12.json`, `saramin.json`)이고 주소를 쓰지 않는다.
- [ ] `FeedDependencies { fetcher: any FeedFetching, saraminKeyStore: any APIKeyStore, cacheDirectory: URL }`, `AppEnvironment.feeds`(모드별: 내 판단 6), `AppEnvironment.init(…, feeds: FeedDependencies? = nil)`
- [ ] `FeedPhase` 표현: `struct FeedState<Value> { value: Value?, fetchedAt: Date?, isLoading: Bool, refreshFailed: Bool }` + 화면용 `status`(loading / loaded / staleFailed / failed / empty)
- [ ] `@MainActor @Observable final class NewsFeedModel`(출처 `.hackerNews`/`.geekNews`): `state`, `refresh(now:)`, `refreshIfStale(now:)`(30분), 캐시 읽기는 `init`에서.
- [ ] `MaeilMailModel`: `track`(UserDefaults 기억), `question`, `blocks`, `refresh(today:now:)`, 목차·본문 캐시(번호별).
- [ ] `JobsModel`: `status`(noKey / badKey / quotaExceeded / loading / loaded / staleFailed / failed), `groups`, `refresh(now:)`, `refreshIfStale(now:)`(6시간, 한도 초과면 같은 KST 날에는 자동 재호출 없음), 키 없으면 요청 안 보냄, 키 틀림이면 캐시 숨김, `URLError`를 `SaraminError.failed`로 바꿈.
- [ ] `FeedCenter`(넷을 묶음, `refreshAll`, `refreshIfStale`), `AppScreens.feeds`(맥만)
- [ ] 테스트(`ThinkTodoTests/`): 가짜 fetcher(요청 기록, 주소별 응답)로 상태 전이·캐시·기한, `.test` 환경이 거절 fetcher와 메모리 키를 쓰는지, **키 누출**(fetcher가 `failingURL`에 키가 든 `URLError`를 던질 때 모델의 오류 값·`String(describing:)`·캐시 폴더 모든 파일에 `"test-key"`가 없음), 키 없을 때 요청 0건.

### (c) 배치 — 4칸/접힌 칸, 한 주 띠·옆 칸 제거

- [ ] `MacLayout`: 상수(사이드바 300, 읽을거리 320, 채용 300, 곁 칸 300, 여백 12, 칸 사이 12, 오늘 최소 360, wide 기준 1440), `Tier { compact, wide }`, `Column { today, reading, jobs, aside, detail }`, `make(width:hasSelection:)`, `width(of:in:)` 같은 폭 계산. `showsOverdueInPicked`/`showsCandidatesInPicked` 삭제.
- [ ] `MacLayoutTests` 재작성: 설계 2절 표, 1000~2000 전 구간에서 오늘 칸 ≥ 360이고 폭 합이 맞는지.
- [ ] `MacBoardPanel` 재작성(주 머리·띠 제거, 칸 줄), 읽을거리·채용·곁 칸은 이 단계에서 빈 자리표시 뷰.
- [ ] 삭제: `WeekStrip`, `SideDayColumn`, `MacAsideColumn`, `WeekDayCell`, `WeekTicks`(+`WeekTicksTests`), `AppScreens.before/after`, `MacRoot.addTo`.
- [ ] 같은 커밋에서 `AXPressTests`, `MacBoardRenderTests`, `AppScreensTests`, `BoardComponentTextTests`, `MacDetailSlot`(tier 이름)을 맞춘다.

### (d) 사이드바

- [ ] `MonthView(…, cellHeight: CGFloat = 54)`(iOS 호출부 불변), 맥은 46.
- [ ] `MacSidebar`: 큰 날짜(56, 요일, "2026년 12월"), 진행 상자(`DayProgressRing` 56/5, "2 / 9 완료", `TodayBriefing.message`, 없으면 "할 일 없음"), 달력 상자(`MonthView`), 주 카테고리 상자(제목 규칙), "밀린 일" 줄 삭제.
- [ ] 삭제: `MiniMonthView`, `FillingCircle`, `FillLevel`, `FillState`(+테스트).
- [ ] AXPress: 달력 날짜 누르기, 큰 날짜 누르기, 카테고리 줄.

### (e) 오늘 칸

- [ ] `PickedDayColumn` 머리: 제목·부제(설계 5절), `‹ 오늘 ›`(접근성 "이전 날", "오늘로", "다음 날"; 오늘이면 "오늘" 비활성). 글은 순수 함수 `TodayColumnText.title/subtitle(date:today:done:total:)`로 빼서 테스트.
- [ ] 밀린 일(오늘일 때만) → 카테고리별 → 루틴 후보(항상).

### (f) 읽을거리 — `ThinkTodo/Views/Mac/Reading/`

- [ ] `FeedCardHeader`(이름, 가져온 때, 새로 고침, "열기"), `NewsCard`, `MaeilMailCard`(전환, 색조, "답 보기" 펼침, "원문 열기"), `ReadingColumn`(세로 3등분), 상태별 모양(설계 6.3절).
- [ ] 접근성: 항목 버튼 이름 "제목, 작은 글", 힌트 "브라우저에서 엽니다", 카드 머리 머리글 특성, 전환은 선택 특성.
- [ ] AXPress: 항목을 누르면 기록된 URL, 전환, 새로 고침.

### (g) 채용 — `ThinkTodo/Views/Mac/Jobs/`, 설정

- [ ] `JobsColumn`(머리, 묶음, 항목, 상태별 글, 맨 아랫줄 "자소설닷컴 열기 ↗"·"사람인 제공"), `MacAsideSwitch`(좁은 창 `[읽을거리 | 채용]`, `@AppStorage`).
- [ ] `SaraminKeyModel`(`keyText`, `hasKey`, `message`, `save()`, `clear()`, `check()`), `SettingsView` "채용공고" 구역(맥만, 설계 8.2절), 저장·지우기 뒤 채용 칸 새로 고침.
- [ ] "설정 열기" → `MacRoot.show(.settings)`.
- [ ] 테스트: `SaraminKeyModelTests`(메모리 저장소, 연결 확인 네 결과, 키가 메시지에 없음), AXPress(자소설 단추가 `https://jasoseol.com/`만 넘김, "설정 열기").

### (h) 갤러리·정리

- [ ] `ComponentGallery` `macBoard` 구역을 새 부품(링 진행 상자, 뉴스 카드 상태, 매일메일 카드 두 색조, 채용 항목)으로 바꾼다. `ComponentGalleryTests` 갱신.
- [ ] 쓰이지 않는 코드·테스트 정리, 렌더 PNG(1000/1280/1440/1512, 고른 상태, 좁은 창 채용 쪽)를 뽑아 눈으로 본다(하위 에이전트).

### 끝

- [ ] `opus-reviewer` 브랜치 전체 리뷰 1회 → 수정 → Sonnet diff 재리뷰
- [ ] 코어·맥 테스트, iOS 시뮬레이터 빌드

## 진행 기록

(작업이 끝날 때마다 커밋 해시와 확정된 사실을 여기에 적는다.)

- (a) 코어 순수 함수 끝. 코어 346개 통과(새 85개). 더한 것: `FeedParseError.malformed`, `FeedLink.openable`은 host도 본다. `published_min`은 Unix 초로 보낸다(문서상 datetime·Unix 둘 다 가능, **실제 키로 확인 필요**). 성공 본문에 `code`가 섞여 오면 오류로 읽는다(**확인 필요**). `SaraminAPI.request`의 `count`는 1...110.
- (b) fetcher·모델·캐시 끝. 맥 640개 통과(새 118개), iOS 빌드 성공. `ThinkTodo/Feeds/`: `FeedFetchers`, `FeedCache`, `FeedState`(+`FeedStatus`), `FeedDependencies`(`defaults` 필드 추가), `NewsFeedModel`, `MaeilMailModel`, `JobsModel`, `SaraminCheck`, `FeedCenter`. `AppEnvironment.feeds`, `AppScreens.feeds`(맥만). 아직 아무도 자동으로 refresh를 부르지 않는다. 테스트 가짜는 `ThinkTodoTests/FeedTestSupport.swift`. xcodebuild 출력 거르기는 `grep -E "^/.*error:|Test run with|TEST (SUCCEEDED|FAILED)|✘"`.

### (c)(d)(e) 결과 — 커밋 `10502b2`, `4fc5d5e`, `f8fa39b`
- 맥 테스트 644개 통과(직접 재확인), iOS 빌드 성공(하위 에이전트 보고).
- `MonthView` 날짜 버튼: 맥에서 AXPress 실패 확인 → `#if !os(macOS)`로 `.ignore`를 iOS에만 남김. `cellHeight` 기본 54, 맥 46.
- 읽을거리·채용·곁 칸은 자리표시(`ReadingColumn`, `JobsColumn`, `MacAsideSwitch`).
- 판단: 할 일 0개일 때 부제 "… · 할 일 없음", 큰 날짜 접근성 "오늘 날짜, 12월 1일 화요일", 카테고리로 거르는 중 0개면 "할 일 없음"(그대로 둠), `BoardComponentTextTests` 삭제.
- 눈으로 본 것: 1000/1280/1440(선택)/1512 렌더. 달력 상자 아래 빈 공간은 그대로.

### (f)(g)(h) 결과 — 커밋 `760bc3a`, `51abdfd`, `4895641`
- 맥 테스트 711개(하위 에이전트 보고, 아래에서 직접 재확인), iOS 빌드 성공(보고).
- 설계와 다른 곳: 카드 순서 긱뉴스→해커뉴스→매일메일(스케치 따름), 곁 칸 전환을 두 쪽 모두 상자 바깥 위에 둠, 한도 초과 글에 "저장해 둔 목록이에요" 덧붙임, 연결 확인은 입력한 키로만(저장 안 함).
- 알려진 한계: `JobsModel.refresh`가 받는 중이면 건너뛰어, 받는 도중 키를 바꾸면 옛 키 응답이 닿을 수 있음(리뷰에서 판단).
- 못 본 것: 채용 빈 목록 PNG.

### 리뷰와 수정 (2026-12-02)

- opus-reviewer 전체 리뷰 1회. 반드시 고칠 것 2, 고치면 좋은 것 3 → `b64b571`.
  - 받는 중 키가 바뀌면 옛 응답을 버린다(`JobsModel.generation`, `keyChanged(now:)`).
  - 키가 없으면 신선한 캐시도 보이지 않는다(`refreshIfStale`이 키를 먼저 본다).
  - 매일메일이 HTTP 오류 글("429: …")을 답으로 캐시하지 않는다(`isHTTPErrorText`).
  - 날짜가 바뀌면 피드를 다시 확인한다(`MacRoot.onChange(of: screens.todayDate)`).
  - 네트워크 오류가 `badKey` 표시를 지우지 않는다.
- 수정 중 드러난 두 건 → `58d255f`.
  - `noKey` 표시 뒤 키가 생기면 캐시가 신선해도 받는다(키 읽기가 한 번 비었을 때 6시간 남던 문제).
  - `keyChanged`는 옛 키의 `badKey` 표시를 물려주지 않는다.
- 수정 범위 재리뷰(Sonnet, `4895641..HEAD`): 지적 1건(서버가 noKey를 주면 매번 다시 받음)은 성립하지 않는다. `SaraminAPI.parse`는 `noKey`를 던지지 않는다(code 1·2 → `badKey`).
- 최종 확인(`58d255f`, 직접 실행): 코어 346 통과, 맥 725 통과, iOS 시뮬레이터 빌드 성공.

### 남긴 한계

- 밤새 켜 둔 앱이 앞으로 올 때 `didBecomeActive`와 `refreshForToday`의 순서에 따라 매일메일 질문이 다음 활성화까지 어제 것으로 남을 수 있다(`MaeilMailModel` 설계 변경 필요).
- `MacRoot.onChange(of: todayDate)` 자체는 테스트가 직접 덮지 못한다.
- `KeychainAPIKeyStore`(`.persistent` 분기)는 단위 테스트하지 않았다.
- 맥 앱을 실행해 눈으로 본 화면은 없다. 화면 밖 렌더 PNG와 접근성 테스트뿐이다.
- "키가 틀림" 뒤 새 키를 저장했는데 첫 받기가 네트워크 오류로 실패하면, 확인되지 않은 새 키로 저장해 둔 목록이 다시 보인다(`staleFailed`). `isStale`이 `fetchedAt`만 보므로 캐시가 신선하면 최대 6시간 그대로다. 옛 키의 "틀림"을 새 키에 물려주는 것보다 낫다고 본 선택이며(내 판단), 제대로 풀려면 "미확인" 상태가 따로 필요하다.
- 한도에 걸린 날 키 읽기가 한 번 비었다가 돌아오면 요청이 한 번 더 나간다(응답 뒤 다시 한도 표시로 돌아와 반복되지는 않는다).
