# 동기화·인증 계약 (v1)

앱(Swift), 서버(Spring Boot), 이전 스크립트가 모두 이 문서를 따른다. 설계 문서 7~9장을 구현 가능한 수준으로 고정한 것이다. 이 문서와 코드가 다르면 코드를 고친다. 계약을 바꿔야 하면 먼저 이 문서를 고치고 총괄(메인 세션)에게 알린다.

## 1. 값 형식

| 값        | 형식                                                                  | 예                                     |
| --------- | --------------------------------------------------------------------- | -------------------------------------- |
| id        | 소문자 UUID 문자열                                                    | `3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b` |
| 시각      | UTC, ISO-8601, 밀리초 3자리, `Z` 접미사                               | `2026-11-30T05:04:51.349Z`             |
| 달력 날짜 | `YYYY-MM-DD`. 시간대 변환을 하지 않는다                               | `2026-12-01`                           |
| weekdays  | 정수 배열. 1=월 … 7=일(ISO-8601). 오름차순, 중복 없음, 비어 있지 않음 | `[1,2,3,4,5,6,7]`                      |
| color     | `#RRGGBB` 대문자                                                      | `#F2C94C`                              |
| sortOrder | 32비트 정수. 작은 값이 위                                                    | `0`                                    |
| 없음      | JSON `null`. 키는 생략하지 않는다                                     | `"memo": null`                         |

- 문자열 길이는 UTF-16 코드 유닛으로 센다(Swift `utf16.count`, Java `String.length()`). 기기는 앞뒤 공백을 지운 뒤 세어서 보내고, 서버는 받은 문자열을 그대로 센다.
- 문자열에는 NUL(U+0000)과 짝 없는 서로게이트를 넣지 않는다. 서버는 거절한다.
- 시각과 달력 날짜의 연도는 0001~9999.

기기는 `updatedAt`을 밀리초로 잘라서 저장한다. 서버는 받은 문자열 값을 그대로 저장하고 그대로 돌려준다(재포맷으로 값이 달라지면 안 된다).

## 2. 레코드

공통 필드: `id`, `createdAt`, `updatedAt`, `deletedAt`(없으면 `null`).

```
Category     name:string(1..50), color, sortOrder
Todo         date, title:string(1..200), memo:string|null, categoryId:id|null,
             isDone:bool, doneAt:시각|null, sortOrder, routineId:id|null
Routine      title:string(1..200), memo:string|null, categoryId:id|null,
             weekdays, startDate:달력 날짜, sortOrder, isActive:bool
RoutineSkip  routineId:id, date:달력 날짜
```

- 서버는 `categoryId`, `routineId`에 외래 키 제약을 걸지 않는다. 참조 대상이 아직 안 올라왔거나 삭제된 상태로도 레코드가 도착할 수 있다.
- `isDone == true`이면 `doneAt`이 있어야 하고, `false`이면 `null`이다.

## 3. 결정적 id (UUID v5)

- 네임스페이스: `4a8a90ee-3372-595a-9127-3a071a77329e`
- 루틴에서 만든 Todo: 이름 = `todo:{routineId}:{후보 날짜}`
- RoutineSkip: 이름 = `skip:{routineId}:{date}`
- `routineId`는 소문자, 날짜는 `YYYY-MM-DD`, 이름은 UTF-8.

검증값(세 구현 모두 이 값을 내는 테스트를 가진다):

| routineId                              | 날짜         | 종류 | 결과                                   |
| -------------------------------------- | ------------ | ---- | -------------------------------------- |
| `3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b` | `2026-12-01` | todo | `bf84153c-1d2b-50b8-acf4-221ed950b28f` |
| `3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b` | `2026-12-01` | skip | `5de3893f-5225-56d7-83f0-7241ad397270` |

미루기로 Todo의 `date`가 바뀌어도 id는 처음 후보 날짜로 만든 값 그대로다.

## 4. 병합 규칙

서버와 기기가 같은 규칙을 쓴다. `기존` = 이미 가진 레코드, `수신` = 새로 받은 레코드.

| 순서 | 조건                                | 결과                  |
| ---- | ----------------------------------- | --------------------- |
| 1    | 기존이 없다                         | 수신을 저장 (APPLIED) |
| 2    | 기존에 `deletedAt`이 있다           | 기존 유지 (IGNORED)   |
| 3    | 수신에 `deletedAt`이 있다           | 수신을 저장 (APPLIED) |
| 4    | 수신 `updatedAt` > 기존 `updatedAt` | 수신을 저장 (APPLIED) |
| 5    | 그 외(같거나 이전)                  | 기존 유지 (IGNORED)   |

- 2번이 "삭제는 항상 이긴다"이다. 삭제된 레코드는 어떤 수신으로도 바뀌지 않는다.
- 3번은 `updatedAt`을 비교하지 않는다. 늦게 도착한 오래된 삭제도 이긴다.
- 같은 레코드를 다시 보내면 5번에 걸려 아무것도 바뀌지 않는다(멱등).
- 서버는 APPLIED일 때만 `serverSeq`를 새로 매긴다.

## 5. API

기본 경로 `/api/v1`. 요청·응답은 `application/json; charset=utf-8`. 인증이 필요한 호출은 `Authorization: Bearer {accessToken}`.

### POST /auth/login

요청 `{ "username": string, "password": string }`
응답 200 `{ "accessToken": string, "refreshToken": string, "accessExpiresAt": 시각 }`
실패 401 (본문 없음). 계정은 서버 환경 변수 `APP_USERNAME`, `APP_PASSWORD_HASH`(bcrypt) 하나뿐이다.

### POST /auth/refresh

요청 `{ "refreshToken": string }` → 응답은 로그인과 같다. 리프레시 토큰은 쓸 때마다 새것으로 바뀌고 이전 것은 무효가 된다. 실패 401.

- 액세스 토큰: JWT(HS256, 비밀키 환경 변수 `JWT_SECRET`), 수명 15분.
- 리프레시 토큰: 무작위 256비트 문자열, 수명 60일, 서버에는 SHA-256 해시만 저장.
- 회전에 유예 구간은 없다. 리프레시 응답이 유실되면 기기는 다시 로그인한다(1인용이라 감수한다).

### POST /sync/push

요청

```json
{
  "changes": {
    "categories": [ { ...Category } ],
    "todos": [ { ...Todo } ],
    "routines": [ { ...Routine } ],
    "routineSkips": [ { ...RoutineSkip } ]
  }
}
```

- 네 키는 항상 있고, 없으면 빈 배열이다. 한 요청의 레코드 합계는 500개 이하.

응답 200

```json
{
  "results": [ { "type": "todo", "id": "…", "status": "APPLIED" } ],
  "rejected": [ { ...서버가 유지한 레코드, "type": "todo" } ],
  "serverSeq": 1234
}
```

- `type`은 `category` | `todo` | `routine` | `routineSkip`.
- `results`는 보낸 레코드마다 하나씩. 순서는 종류 고정(categories → todos → routines → routineSkips), 같은 종류 안에서는 보낸 순서. 기기는 순서에 기대지 말고 `(type, id)`로 대응시킨다.
- `rejected`에는 IGNORED된 레코드의 서버 쪽 현재 상태가 들어간다. 기기는 이것을 4장 규칙으로 로컬에 병합한다.
- `serverSeq`는 이 요청을 처리한 뒤 서버의 최신 변경 번호.
- 형식이 틀린 레코드가 하나라도 있으면 전체를 400으로 거절하고 아무것도 저장하지 않는다. 본문 `{ "error": string }`. 값이 `null`인 필드의 키를 생략한 것도 형식 오류다. 모르는 키는 무시한다.
- 서버는 push 전체를 한 트랜잭션에서 처리하고, 트랜잭션 수준 권고 잠금(advisory lock) 하나로 push끼리 직렬화한다. 변경 번호 순서와 커밋 순서가 어긋나 pull이 변경을 놓치는 일을 막기 위해서다.

### GET /sync/pull?since={seq}&limit={n}

- `since` 기본 0, `limit` 기본 500(최대 1000, 넘으면 1000으로 줄인다). `since < 0`, `limit < 1`, 숫자가 아닌 값은 400.
- `serverSeq > since`인 레코드를 `serverSeq` 오름차순으로 최대 `limit`개.

응답 200

```json
{
  "changes": {
    "categories": [],
    "todos": [],
    "routines": [],
    "routineSkips": []
  },
  "nextSeq": 1234,
  "hasMore": false
}
```

- `nextSeq`는 이번에 돌려준 레코드 중 가장 큰 `serverSeq`. 돌려준 게 없으면 `since` 그대로.
- `hasMore`가 `true`이면 기기는 `since = nextSeq`로 이어서 부른다.
- 삭제 표시된 레코드도 포함한다. 레코드 본문에 `serverSeq`는 넣지 않는다.

### GET /health

인증 없이 200 `{ "status": "ok" }`.

## 6. 기기 동작

1. 로컬 변경은 즉시 로컬 저장소에 쓰고 그 레코드를 "미전송"으로 표시한다. 삭제를 포함한 모든 로컬 변경은 `updatedAt = max(지금, 이전 updatedAt + 1ms)`로 올린다(같은 밀리초의 두 번째 수정이나 push 도중의 삭제가 묻히지 않게).
2. 동기화 한 번 = push(미전송이 있으면) → pull(`hasMore`가 `false`가 될 때까지).
3. push 성공 시: 보낸 시점 이후에 다시 바뀌지 않은 레코드만 미전송 표시를 지운다. `rejected`는 4장 규칙으로 병합한다.
4. pull로 받은 레코드도 4장 규칙으로 병합한다. 로컬에 미전송 변경이 있어도 같은 규칙이다(진 쪽은 미전송 표시를 지운다).
5. 401을 받으면 리프레시를 한 번 시도하고, 그것도 401이면 로그인 화면으로 보낸다. 로컬 데이터는 지우지 않는다.
6. 네트워크 실패는 조용히 넘기고 다음 기회에 다시 한다.
7. 기기는 1~2장의 형식 규칙(길이, NUL 금지, 연도 0001~9999, 32비트 정수 범위의 `sortOrder`)을 로컬에 쓰기 전에 검사해, 서버가 400으로 거절할 레코드를 만들지 않는다.
8. 그래도 push가 400이면 네트워크 실패와 구분한다. 미전송 표시는 그대로 두고, pull은 계속하고, 동기화 결과로 드러낸다.
