# todo mate Firestore 구조 (선례 조사, M1)

todo mate에 쌓인 목표·할 일을 일회성 스크립트로 뽑아 `docs/sync-contract.md` 형식으로 옮기기 위한 근거 문서다. 두 공개 선례의 코드를 읽고 정리했다. todo mate 서비스에는 로그인하거나 요청을 보내지 않았다. 따라서 이 문서의 어떤 내용도 실제 응답으로 검증되지 않았다.

## 0. 출처와 근거 등급

| 약칭    | 저장소                            | 기준 커밋                        | 성격                                                                                                                                                                                                                                |
| ------- | --------------------------------- | -------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **[M]** | `son-daehyeon/todomate-mcp`       | `e9291c8` (main, 2026-10-20)     | 비공식 MCP 서버. 실계정으로 조회·추가·수정·삭제를 돌리는 점검 스크립트(`src/check.js`)가 있고, README에 "사용 중"이라고 적혀 있다.                                                                                                  |
| **[B]** | `wwwcomcomcomcom/todobuddy` PR #4 | head `26ca61a` (2026-10-06 머지) | Flutter 앱의 "투두메이트에서 가져오기" 기능. PR 본문에 "실제 투두메이트 계정으로 라이브 테스트 (계정이 없어 미실행)"이라고 적혀 있다. `app/lib/services/todomate_client.dart`는 이후 master에서 바뀌지 않았다(blob `3dba653` 동일). |

인용 형식은 `[M] src/todomate.js:62`처럼 쓴다.

근거 등급:

- **확인(읽기)**: [M]이 앱이 만든 문서에서 읽는 키다. 작성자가 실사용 중이라는 정황이 있다. 다만 `src/check.js`가 앱 문서에 대해 단언하는 것은 `:24` 하나뿐이고, 그마저 키가 없어도 통과한다(`Boolean(t.isDone)`, 빈 배열의 `every`). `memo`, `routineID`, `remindAt`도 truthy 검사로만 읽어서 키가 없으면 조용히 지나간다(`src/todomate.js:63-65`). 그러니 "키 이름과 형식이 맞을 가능성이 높다"는 뜻일 뿐, 검증된 사실은 아니다.
- **확인(쓰기)**: [M]이 새 문서를 만들 때 넣는 필드다. 앱이 만든 문서에도 같은 필드가 있는지는 **추정**이다.
- **[B] 미검증**: [B]만 읽는 필드다. 실계정 테스트를 거치지 않은 코드다.
- **추정**: 선례 코드에는 없고 Firestore 일반 지식이나 정황으로 짐작한 내용이다.
- **미확인**: 선례로 알 수 없다. 추출 스크립트가 원본을 덤프해서 직접 확인해야 한다.

## 1. 프로젝트와 접속 정보

| 항목                    | 값                                                                                                     | 근거                                                                                                  |
| ----------------------- | ------------------------------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------------- |
| Firebase 프로젝트 id    | `mate-914f3`                                                                                           | 확인: [M] `src/client.js:7`, [B] `todomate_client.dart:59`. 두 선례가 같은 값을 쓴다.                 |
| Firestore 기본 URL      | `https://firestore.googleapis.com/v1/projects/mate-914f3/databases/(default)/documents`                | 확인: [M] `src/client.js:7`, [B] `todomate_client.dart:60-61`                                         |
| Web API 키              | [M]은 키를 하드코딩한다(값은 이 문서에 옮기지 않음, 출처 파일에서 읽는다)                                         | 확인: [M] `src/client.js:6`. Firebase 웹 설정값이라 비밀값은 아니다.                                  |
| API 키를 받는 다른 경로 | [B]는 하드코딩하지 않고 `https://www.todomate.net/__/firebase/init.json`의 `apiKey`를 실행 중에 읽는다 | [B] 미검증: `todomate_client.dart:57`, `:82-93`. 이 값이 [M]의 하드코딩 키와 같은지는 **미확인**이다. |

## 2. 로그인 방식

두 선례 모두 Firebase Auth REST로 ID 토큰을 얻고, Firestore REST 요청에 `Authorization: Bearer {idToken}`을 붙인다. 확인: [M] `src/client.js:71-76`, [B] `todomate_client.dart:153-158`.

### 2.1 리프레시 토큰 교환 ([M])

1. `node src/index.js login`을 실행하면 별도 프로필로 크롬이 원격 디버깅 포트 9339를 열고 `https://todomate.net/`을 띄운다. 사용자는 평소처럼 로그인한다. 확인: [M] `src/index.js:43-54`.
2. 2초마다 페이지의 IndexedDB `firebaseLocalStorageDb` / `firebaseLocalStorage`를 읽는다. `fbase_key`가 `firebase:authUser`로 시작하는 항목에서 `uid`, `email`, `stsTokenManager.refreshToken`을 꺼낸다. 확인: [M] `src/index.js:12-22`, `:56-63`.
3. 꺼낸 값으로 카테고리 조회가 성공하면 `{uid, email, refreshToken}`을 `~/.config/todomate-mcp/credentials.json`에 권한 600으로 저장한다. 확인: [M] `src/index.js:64-67`, `src/client.js:13-18`.
4. 요청할 때는 `POST https://securetoken.googleapis.com/v1/token?key={API_KEY}`에 폼 인코딩으로 `grant_type=refresh_token&refresh_token=...`을 보낸다. 응답의 `id_token`과 `expires_in`(초)을 쓰고, 만료 60초 전에 갱신한다. 새 `refresh_token`이 오면 파일을 갱신한다. 확인: [M] `src/client.js:53-69`.

- 장점: 비밀번호를 다루지 않는다. README는 구글·애플·카카오·이메일 로그인 모두 된다고 주장한다([M] `README.md:16`). 다만 이 주장은 README에만 있고 코드로 확인되는 것은 아니다.
- 단점: 크롬(macOS 기본 경로)과 원격 디버깅이 필요하다. 리프레시 토큰은 계정 전체 권한을 가진 자격증명이므로 보관과 폐기에 주의해야 한다.
- 이 방식에서 `uid`는 IndexedDB의 `user.uid`에서 온다. 확인: [M] `src/index.js:63`.

### 2.2 이메일·비밀번호 로그인 ([B])

- `POST https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key={apiKey}`에 JSON `{email, password, returnSecureToken: true}`를 보낸다. 응답의 `idToken`과 `localId`(=uid)를 쓴다. [B] 미검증: `todomate_client.dart:58`, `:68-80`.
- 토큰을 갱신하지 않는다. ID 토큰의 수명은 약 1시간이다(추정, Firebase 일반 지식). 일회성 추출에는 충분할 가능성이 높다.
- 구글·애플 로그인 계정은 비밀번호 자격증명이 없어서 이 방식이 안 된다고 코드 주석이 밝힌다. [B] `todomate_client.dart:50-51`, `:99-103`.

### 2.3 스크립트 설계에 주는 함의

- 사용자 계정이 어떤 수단으로 로그인하는지 **미확인**이다. 이메일 계정이 아니면 2.2는 쓸 수 없다.
- 어느 방식이든 비밀번호나 토큰 입력은 사용자가 직접 해야 한다. 스크립트는 토큰을 파일이나 로그에 남기지 않는 편이 안전하다.

## 3. 컬렉션 경로와 조회

두 컬렉션 모두 **최상위 컬렉션**이다. 사용자별 하위 컬렉션이 아니라 소유자 필드로 거른다.

| 컬렉션                   | 소유자 필터       | 근거                                                              |
| ------------------------ | ----------------- | ----------------------------------------------------------------- |
| `Goal` (목표 = 카테고리) | `userID == uid`   | 확인: [M] `src/todomate.js:31-37`, [B] `todomate_client.dart:115` |
| `TodoItem` (할 일)       | `writerID == uid` | 확인: [M] `src/todomate.js:76-81`, [B] `todomate_client.dart:118` |

조회는 `POST {DB}:runQuery`에 `{structuredQuery: {...}}`를 보낸다. 응답은 배열이며, 원소 중 `document`가 있는 것만 결과다. 확인: [M] `src/client.js:83-86`, [B] `todomate_client.dart:152-183`.

- [M]의 할 일 조회는 `writerID EQUAL uid` AND `date >= from` AND `date <= to` 조건에 `orderBy date ASC, __name__ ASC`를 붙인다. 확인: [M] `src/todomate.js:74-88`. 등호와 범위 필터, 정렬이 섞인 조합이라 복합 색인이 필요할 것이다. 점검 스크립트가 이 조회를 실행하므로 색인이 이미 있다고 보는 것은 **추정**이다([M] `src/check.js:23`).
- [B]는 날짜 조건 없이 `writerID EQUAL uid`만으로 사용자의 모든 할 일을 한 번에 받고, 날짜는 클라이언트에서 거른다. [B] 미검증: `todomate_client.dart:118-129`.
- 소유자 필터 없이 조회하면 보안 규칙에 막힐 것이라는 짐작은 **추정**이다. 두 선례 모두 늘 소유자 필터를 건다.
- 문서 하나를 읽을 때는 `GET {DB}/{collection}/{id}`를 쓴다. 확인: [M] `src/client.js:88-90`.

## 4. 문서 필드

값은 Firestore REST 인코딩으로 온다(`integerValue`는 문자열, `nullValue`, `booleanValue`, `stringValue`, `arrayValue`, `mapValue`). 확인: [M] `src/client.js:20-39`, [B] `todomate_client.dart:185-204`. 두 선례의 디코더는 `timestampValue`를 문자열로 넘길 뿐, 그 타입을 쓰는 필드는 나오지 않는다.

### 4.1 Goal

| 필드           | 타입(관찰)         | 의미                                                             | 등급 / 근거                                                                                                                                   |
| -------------- | ------------------ | ---------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| (문서 이름)    | 문자열             | 문서 id                                                          | [B] `todomate_client.dart:179`. `name`의 마지막 경로 조각을 쓴다.                                                                             |
| `id`           | 문자열             | 문서 id와 같은 값(추정)                                          | 확인(읽기): [M] `src/todomate.js:42`, `:47`. [M]의 `fromFields`는 문서 이름을 넣지 않으므로 이 값은 필드에서 온다.                            |
| `userID`       | 문자열             | 소유자 uid                                                       | 확인(읽기): [M] `src/todomate.js:34`                                                                                                          |
| `title`        | 문자열             | 목표 이름                                                        | 확인(읽기): [M] `src/todomate.js:42`, [B] `:136`                                                                                              |
| `priority`     | 숫자               | 정렬 키. [M]은 **내림차순**으로 정렬하고, 값이 없으면 0으로 본다 | 확인(읽기): [M] `src/todomate.js:36`. 앱 화면의 표시 순서와 같은지는 **추정**이다.                                                            |
| `finishType`   | null이 아니면 종료 | 종료(완료·보관) 표시. null이면 진행 중                           | 확인(읽기): [M] `src/todomate.js:41-42`, `:46`. null이 아닐 때의 값 종류는 **미확인**이다.                                                    |
| `crewId`       | 있으면 크루 목표   | 크루(그룹) 목표                                                  | 확인(읽기): [M] `src/todomate.js:42`                                                                                                          |
| `color`        | 정수               | 안드로이드 ARGB 색                                               | [B] 미검증: `todomate_client.dart:35-36`, `:137`. 변환식은 `0xFF000000 \| (value & 0xFFFFFF)`이다([B] `todomate_import_screen.dart:206-207`). |
| `visibility`   | 문자열             | `'private'`이면 비공개. 그 밖의 값은 미확인                      | [B] 미검증: `todomate_client.dart:138`                                                                                                        |
| 생성·수정 시각 | —                  | —                                                                | **미확인**. 두 선례 모두 Goal에서 이런 필드를 읽지 않는다.                                                                                    |

### 4.2 TodoItem

| 필드                                              | 타입(관찰)       | 의미                                                                   | 등급 / 근거                                                                                                                                                                                                                          |
| ------------------------------------------------- | ---------------- | ---------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| (문서 이름) / `id`                                | 문자열           | 문서 id. [M]이 만드는 id는 `uid` 뒤에 20자 무작위 영숫자를 붙인 것이다 | 확인(쓰기): [M] `src/todomate.js:100-102`, `src/client.js:110-113`. 앱이 만든 문서도 이 규칙을 따르는지는 **미확인**이다.                                                                                                            |
| `writerID`                                        | 문자열           | 작성자 uid                                                             | 확인(읽기): [M] `src/todomate.js:81`, `:117`                                                                                                                                                                                         |
| `goalID`                                          | 문자열 \| null   | 소속 Goal id                                                           | 확인(읽기): [M] `src/todomate.js:60`, `:93`. [B]는 null도 처리한다(`todomate_client.dart:127-128`).                                                                                                                                  |
| `content`                                         | 문자열           | 할 일 제목                                                             | 확인(읽기): [M] `src/todomate.js:61`, [B] `:142`                                                                                                                                                                                     |
| `date`                                            | 정수(ms)         | 날짜. **해당 날짜 UTC 자정의 epoch 밀리초**다                          | 확인(읽기): [M] `src/todomate.js:5-10`, `:19`, `:59`, `README.md:17`. [B]도 같은 해석을 쓴다(`todomate_client.dart:120-126`, `:143`). [B]가 `date`가 정수가 아닌 문서를 건너뛰는 것(`:126`)으로 보아 예외 문서가 있을 수 있다(추정). |
| `isDone`                                          | bool             | 완료 여부                                                              | 확인(읽기): [M] `src/todomate.js:62`. 5.1의 충돌을 보라.                                                                                                                                                                             |
| `completed`                                       | bool             | 완료 여부([B]의 해석)                                                  | [B] 미검증: `todomate_client.dart:144`. 5.1을 보라.                                                                                                                                                                                  |
| `doneTime`                                        | 정수(ms) \| null | 완료 시각(epoch ms)                                                    | 확인(쓰기): [M] `src/todomate.js:104`, `:132`. 읽기 경로에는 없다.                                                                                                                                                                   |
| `createTime`                                      | 정수(ms)         | 생성 시각(epoch ms)                                                    | 확인(쓰기): [M] `src/todomate.js:103`. 읽기 경로에는 없다.                                                                                                                                                                           |
| `memo`                                            | 문자열 \| null   | 메모. [M]은 빈 문자열을 null로 쓴다                                    | 확인(읽기): [M] `src/todomate.js:64`, `:130`                                                                                                                                                                                         |
| `isMemoPublic`                                    | bool \| null     | 메모 공개 여부                                                         | 확인(쓰기): [M] `src/todomate.js:106`                                                                                                                                                                                                |
| `routineID`                                       | 문자열 \| null   | 루틴에서 생긴 할 일이면 루틴 id                                        | 확인(읽기): [M] `src/todomate.js:65`, `:102`                                                                                                                                                                                         |
| `remindAt`                                        | 정수(ms) \| null | 알림 시각. **로컬 시간대** 기준 epoch ms                               | 확인(읽기): [M] `src/todomate.js:12-17`, `:63`, `README.md:17`                                                                                                                                                                       |
| `likesTotalCount`, `likes`, `likesTotalSenderIDs` | null(쓰기 시)    | 좋아요                                                                 | 확인(쓰기): [M] `src/todomate.js:105`. 값이 있을 때의 형태는 **미확인**이다.                                                                                                                                                         |
| `photoURL`, `hasPhoto`                            | null(쓰기 시)    | 사진                                                                   | 확인(쓰기): [M] `src/todomate.js:105`                                                                                                                                                                                                |
| `timer`, `hasTimer`, `spentTime`                  | null / false     | 타이머                                                                 | 확인(쓰기): [M] `src/todomate.js:106`, `:132`                                                                                                                                                                                        |
| 수정 시각, 같은 날 안의 정렬 순서                 | —                | —                                                                      | **미확인**. 어느 선례에도 나오지 않는다.                                                                                                                                                                                             |

### 4.3 예시 문서 (구성한 예시)

실제 응답 샘플은 두 선례 어디에도 없다. 아래는 4.1과 4.2의 필드 목록으로 **구성한** 예시다. 값은 모두 가짜다.

```json
{
  "document": {
    "name": "projects/mate-914f3/databases/(default)/documents/Goal/GOAL_ID",
    "fields": {
      "id": { "stringValue": "GOAL_ID" },
      "userID": { "stringValue": "UID" },
      "title": { "stringValue": "운동" },
      "priority": { "integerValue": "3" },
      "finishType": { "nullValue": null },
      "color": { "integerValue": "-14575885" },
      "visibility": { "stringValue": "private" }
    }
  }
}
```

```json
{
  "document": {
    "name": "projects/mate-914f3/databases/(default)/documents/TodoItem/UIDxxxxxxxxxxxxxxxxxxxx",
    "fields": {
      "id": { "stringValue": "UIDxxxxxxxxxxxxxxxxxxxx" },
      "writerID": { "stringValue": "UID" },
      "goalID": { "stringValue": "GOAL_ID" },
      "content": { "stringValue": "스쿼트 50개" },
      "date": { "integerValue": "1764547200000" },
      "isDone": { "booleanValue": true },
      "doneTime": { "integerValue": "1764590400000" },
      "createTime": { "integerValue": "1764500000000" },
      "memo": { "nullValue": null },
      "routineID": { "nullValue": null },
      "remindAt": { "nullValue": null }
    }
  }
}
```

`date` `1764547200000`은 `2025-12-01T00:00:00Z`다. `formatDate`는 `new Date(ms).toISOString().slice(0, 10)`으로 이 값을 `2025-12-01`로 바꾼다([M] `src/todomate.js:19`).

## 5. 날짜·완료·반복·메모 표현 요약

| 주제 | 표현                                                                                                                                                                  | 등급                                                                        |
| ---- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------- |
| 날짜 | `date`는 UTC 자정의 epoch ms다. 시간대 변환 없이 UTC 기준 `YYYY-MM-DD`로 바꾸면 된다                                                                                  | 확인(읽기). 근거는 [M] README의 주장과 미검증인 [B]다. 덤프로 확인해야 한다 |
| 완료 | `isDone`(bool)과 `doneTime`(ms)으로 표현된다                                                                                                                          | 확인. `doneTime`은 쓰기 경로로만 확인했다                                   |
| 반복 | `TodoItem.routineID`로 루틴 출신임만 알 수 있다. 루틴 정의 컬렉션의 이름·필드(요일, 시작일 등)는 **미확인**이다. [M]은 루틴을 다루지 않는다고 밝힌다(`README.md:18`). | 부분 확인                                                                   |
| 메모 | `memo` 문자열 또는 null. 공개 여부는 `isMemoPublic`에 있다                                                                                                            | 확인                                                                        |
| 알림 | `remindAt`. 로컬 시간대 기준 epoch ms다. 계약에는 대응 필드가 없다                                                                                                    | 확인                                                                        |

### 5.1 완료 필드 충돌: `isDone` 대 `completed`

- [M]은 `isDone`을 읽고 쓴다(`src/todomate.js:62`, `:103`, `:132-133`). 점검 스크립트(`src/check.js:31-35`)는 [M]이 직접 쓴 문서를 되읽는 왕복 검사일 뿐이다. 앱이 `isDone`을 쓴다는 증거는 아니다. 근거는 작성자가 실사용 중이라는 정황뿐이다.
- [B]는 `completed`를 읽는다(`todomate_client.dart:144`). 라이브 테스트는 하지 않았고, master에서도 고쳐진 적이 없다.
- 판단(확신 중상): `isDone`이 맞을 가능성이 높다. 그렇다면 [B]는 모든 할 일을 미완료로 가져오는 버그를 안고 있다.
- 스크립트 요구: 원본 문서 몇 건을 덤프해 두 키가 있는지 먼저 확인한다. `isDone`을 우선으로 읽고, 없을 때만 `completed`를 쓴다.

### 5.2 완료 시각 불일치

[M]은 완료를 해제할 때 `isDone=false`만 쓰고 `doneTime`은 지우지 않는다(`src/todomate.js:133`). 그래서 `isDone == false`인데 `doneTime`이 있는 문서가 있을 수 있다. 앱도 같은 동작을 하는지는 **미확인**이다. 반대로 `isDone == true`인데 `doneTime`이 null인 경우가 있는지도 **미확인**이다. 계약은 `isDone == true`이면 `doneAt`이 있어야 하고, `false`이면 `null`이어야 한다(`docs/sync-contract.md:33`).

## 6. 페이지 나누기와 요청 한도

- **페이지 나누기: 선례 없음.** 두 선례 모두 `runQuery`를 한 번 보내고 끝낸다. `limit`, `offset`, `startAt` 커서를 쓰지 않는다([M] `src/todomate.js:74-88`, [B] `todomate_client.dart:152-171`).
- 클라이언트가 스스로 건 범위 제한은 있지만, 서버 한도는 아니다.
  - [M]: 한 번에 최대 93일까지만 조회한다(`src/todomate.js:73`).
  - [B]: 화면에서 고를 수 있는 범위가 최근 30일부터 향후 365일까지다(`todomate_import_screen.dart:28-31`).
- **요청 한도: 선례 없음.** 재시도, 백오프, 속도 제한 처리가 없다.
- 추정(Firestore 일반 지식): `runQuery`에 `limit`이 없으면 일치하는 문서 전부를 스트림 배열로 돌려준다. 기록이 많으면 응답이 크고 오래 걸릴 수 있다.
- 권장(추정): 기간을 나눠 조회한다. 예를 들어 [M]처럼 날짜 범위로 93일씩 끊는다. 또는 `orderBy date, __name__`에 `limit`과 `startAt` 커서를 붙인다. 요청 사이에 짧은 간격을 두고, 429나 5xx 응답이면 백오프한다.

## 7. todo mate 필드 → 계약 필드 대응표 (초안)

계약: `docs/sync-contract.md:5-33`.

### 7.1 Goal → Category

| 계약 필드   | todo mate 원천     | 변환                                                                 | 확신             |
| ----------- | ------------------ | -------------------------------------------------------------------- | ---------------- |
| `id`        | Goal 문서 id       | UUID가 아니다. 새 UUID를 만들어야 한다(규칙은 결정 필요, 8번 참조)   | —                |
| `name`      | `title`            | 1..50자로 자른다. 빈 값 처리 규칙이 필요하다                         | 높음             |
| `color`     | `color`(ARGB 정수) | `value & 0xFFFFFF`를 대문자 `#RRGGBB`로 바꾼다. 없으면 기본색을 쓴다 | 낮음([B] 미검증) |
| `sortOrder` | `priority`         | 내림차순 순위를 0부터 매긴다. priority가 큰 것이 0이다               | 중간             |
| `createdAt` | 없음               | 이전 시각으로 채운다(결정 필요)                                      | —                |
| `updatedAt` | 없음               | 이전 시각으로 채운다(결정 필요)                                      | —                |
| `deletedAt` | `finishType`?      | 8번 참조                                                             | —                |

### 7.2 TodoItem → Todo

| 계약 필드    | todo mate 원천                | 변환                                                                                                     | 확신                                                                                  |
| ------------ | ----------------------------- | -------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| `id`         | TodoItem 문서 id              | UUID가 아니다. 새 UUID를 만들어야 한다(결정 필요)                                                        | —                                                                                     |
| `date`       | `date`(ms)                    | `new Date(ms).toISOString().slice(0,10)`                                                                 | 높음. 단, 덤프로 UTC 자정임을 확인한 뒤의 이야기다. 틀리면 모든 할 일이 하루씩 밀린다 |
| `title`      | `content`                     | `trim` 후 1..200자. 빈 값은 건너뛴다([B]처럼, `todomate_import_screen.dart:139`)                         | 높음                                                                                  |
| `memo`       | `memo`                        | 빈 문자열은 null로 바꾼다                                                                                | 높음                                                                                  |
| `categoryId` | `goalID`                      | Goal id를 새 Category id로 바꾼다. null이면 null                                                         | 높음(목록에 없는 경우는 8번)                                                          |
| `isDone`     | `isDone` (없으면 `completed`) | 그대로                                                                                                   | 중상(5.1)                                                                             |
| `doneAt`     | `doneTime`(ms)                | ISO-8601 밀리초 `Z`. `isDone=false`이면 null로 강제한다. `isDone=true`인데 없으면 채우는 규칙이 필요하다 | 중간(5.2)                                                                             |
| `sortOrder`  | 없음                          | 같은 날 안에서 `createTime`이나 문서 id 순으로 0부터 매긴다(추정)                                        | 낮음                                                                                  |
| `routineId`  | `routineID`                   | 8번 참조                                                                                                 | —                                                                                     |
| `createdAt`  | `createTime`(ms)              | ISO-8601 밀리초 `Z`. 없으면 이전 시각을 쓴다                                                             | 중간(쓰기 경로로만 확인)                                                              |
| `updatedAt`  | 없음                          | 이전 시각 또는 `createTime`(결정 필요)                                                                   | —                                                                                     |
| `deletedAt`  | 없음                          | `null`                                                                                                   | 높음                                                                                  |

대응 필드가 없어 버리는 것:

- Goal: `crewId`, `visibility`
- TodoItem: `remindAt`, `isMemoPublic`, `likes*`, `photoURL`, `hasPhoto`, `timer`, `hasTimer`, `spentTime`, `writerID`

## 8. 대응이 불분명한 필드

1. **id 변환**: todo mate id는 UUID가 아니다. 무작위 v4로 만들면 스크립트를 다시 돌릴 때 중복이 생긴다. todo mate id로 v5를 만들면 다시 돌려도 같은 id가 나오지만, 이름 형식(예: `tm-goal:{id}`)을 계약에 추가해야 한다. 결정이 필요하다.
2. **`finishType`(종료된 목표)**: 계약 Category에는 보관이나 종료 상태가 없다. 셋 중 하나를 골라야 한다. 진행 중인 목표로 옮기기, `deletedAt`을 채우기, 아예 제외하기. 셋째를 고르면 그 목표의 할 일은 `categoryId`가 고아가 된다.
3. **본인 Goal 목록에 없는 `goalID`**: [M]은 이름을 못 찾으면 `goalID`를 그대로 보여 준다(`src/todomate.js:60`). 크루 목표나 다른 소유자의 목표일 가능성이 있다(추정). 이런 할 일은 `categoryId`를 null로 둘지, 별도 카테고리를 만들지 정해야 한다.
4. **`routineID`**: 루틴 정의를 옮기지 않으면 계약의 `routineId`가 가리킬 Routine 레코드가 없다. 계약상 외래 키 제약은 없다(`docs/sync-contract.md:32`). 하지만 기기가 루틴 출신 Todo를 따로 처리한다면 문제가 생긴다. 이 경우 null로 두고 일반 할 일로 옮기는 편이 안전하다(추정). 루틴 컬렉션 자체는 미확인이다.
5. **`doneTime`과 `isDone` 불일치**(5.2): `doneAt` 보정 규칙이 필요하다.
6. **`priority` → `sortOrder`**: 정렬 방향은 [M]의 정렬에서 추론한 것이다. 앱 화면 순서와 같은지는 추정이다.
7. **Todo `sortOrder`, Category와 Todo의 `updatedAt`, Category의 `createdAt`**: 원천 필드가 확인되지 않았다. Firestore REST 응답의 문서 메타데이터 `createTime`/`updateTime`을 쓸 수 있을 것이다(추정). 두 선례 모두 이 메타데이터를 읽지 않는다.
8. **`color`**: [B]만 읽고 검증되지 않았다. 필드 이름과 정수 형식 모두 원본 덤프로 확인해야 한다.
9. **`title` 길이 초과, 빈 제목**: 계약 범위(Category 1..50, Todo 1..200)를 넘을 때 자를지 버릴지 정해야 한다.

## 9. 미확인 목록 (추출 스크립트가 첫 실행에서 덤프로 확인할 것)

- 사용자 계정의 로그인 수단(이메일·비밀번호 가능 여부)
- `init.json`의 `apiKey`와 [M]의 하드코딩 키가 같은지, 그 키가 지금도 유효한지
- 완료 필드 이름: `isDone`인가 `completed`인가
- Goal의 `color`, `visibility` 필드가 있는지와 그 형식
- Goal의 생성·수정 시각 필드
- `finishType`이 가질 수 있는 값
- 앱이 만든 TodoItem에도 `createTime`과 `doneTime`이 있는지
- 앱이 만든 TodoItem의 id 규칙
- 할 일의 수정 시각 필드, 같은 날 안의 정렬 필드
- `date`가 정수가 아닌 문서가 있는지
- 루틴 정의 컬렉션의 이름과 필드
- 페이지 크기와 요청 한도(서버 쪽)
- 날짜 범위와 정렬을 쓰는 복합 색인이 실제로 있는지([M]의 사용으로 추정만 가능)
- 앱이 만든 문서의 `date`가 모두 86400000의 배수(UTC 자정)인지. 아니면 시간대 보정이 필요하다
- 앱이 만든 문서에 `memo`, `routineID`, `remindAt` 키가 실제로 있는지(4.2의 "확인(읽기)"는 키가 없어도 통과하는 코드라 확정이 아니다)
