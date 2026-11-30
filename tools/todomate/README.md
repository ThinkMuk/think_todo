# todo mate 이전 도구

todo mate의 내 목표(Goal)와 할 일(TodoItem)을 내 서버로 한 번 옮기는 도구다. 앱(`app/`)과 서버(`server/`)와는 무관하고, 다 옮기면 쓸 일이 없다. 주기 실행, 증분 동기화, 토큰 저장·갱신은 만들지 않았다.

순서는 세 단계다. 파이썬 3.9 이상, 외부 패키지 없음. 저장소 루트에서 실행한다.

1. 받기: `python3 tools/todomate/extract.py` (이 문서의 아래 절차)
2. 변환과 미리보기: `python3 tools/todomate/transform.py [--raw DIR] [--out DIR]`
   - `tools/todomate/out/`에 `changes.json`과 `report.json`을 쓴다. 덤프가 가정과 다르면 아무것도 쓰지 않고 어디가 몇 건 어긋났는지 알려 준다.
3. 적재: `python3 tools/todomate/load.py --server URL [--out DIR] [--dry-run]`
   - 먼저 `--dry-run`으로 검사와 배치 계획만 확인한 뒤, 빼고 다시 실행한다. 서버 키는 실행 중에 묻는다. 인자, 환경 변수, 파일로는 받지 않고 화면에도 나오지 않는다. `--server`에는 주소만 적는다(경로가 있으면 키를 묻기 전에 거절한다).
   - 키를 명령 인자로 넣지 않는다(`--key 값` 같은 형태). 명령줄에 친 값은 명령이 실패해도 셸 history에 남는다. 이 도구는 모르는 인자를 거절하고 그 값을 출력하지 않지만(종료 코드 2), 셸이 이미 기록한 것은 막지 못한다. 실수로 넣었다면 history 줄을 지우는 것으로 끝내지 말고 키를 바꾼다. 절차는 `docs/deploy.md` 3장 "키 바꾸는 절차"에 있다.
   - 키는 터미널에서 직접 실행할 때만 받는다. 표준 입력이 터미널이 아니면(파이프, `<` 리다이렉트, cron, CI) 키를 읽지 않고 종료 코드 2로 끝난다. 입력이 화면에 그대로 보이거나 파이프에 남지 않게 하려는 것이다. `--dry-run`은 키를 묻지 않아서 터미널이 아니어도 된다.
   - 서버가 키를 거절하면(401) 다시 시도하지 않고 종료 코드 5로 끝난다. 서버에 설정한 키와 같은지 확인하고 다시 실행한다.
   - 서버가 올린 파일과 다른 내용을 유지하고 있으면(같거나 더 새로운 `updatedAt`, 삭제된 상태) 건수와 id 일부를 알리고 종료 코드 9로 끝난다. 전부 IGNORED여도 내용이 같을 때만 0이다.

## 1단계: 받기

원본 서버(`mate-914f3` Firestore)에는 내 todo mate 로그인 토큰으로만 접근한다. 토큰은 터미널 입력창에 한 번 붙여 넣는다.

1. 데스크톱 Chrome에서 https://www.todomate.net 을 열고 Google로 로그인한다.
2. 개발자도구(F12) 콘솔에 아래 스니펫 A를 붙여 실행한다. 토큰이 클립보드에 복사되고 화면에는 길이와 남은 시간(분)만 나온다. 처음 붙여 넣을 때 Chrome 콘솔이 `allow pasting`을 직접 입력하라고 하면 그대로 입력하고 Enter를 누른 뒤 다시 붙여 넣는다.
3. 터미널에서 `python3 tools/todomate/extract.py`를 실행하고, 프롬프트가 나오면 붙여 넣고 Enter를 누른다. 붙여 넣은 글은 화면에 나오지 않는다.
4. 끝나면 `tools/todomate/raw/`에 `Goal.json`, `TodoItem.json`, `manifest.json`이 생긴다(`raw/`는 git에서 제외된다). 건수, 걸린 시간, 토큰 남은 시간이 출력되고, macOS면 클립보드를 비운다. 토큰을 입력한 뒤에는 실패하거나 Ctrl-C로 멈춰도 비운다(비우지 못하면 경고한다).
5. 개발자도구 콘솔 기록을 지운다(Cmd+K 또는 Clear console).

토큰을 채팅, 파일, 셸 히스토리에 붙이지 않는다. 인자나 환경 변수로도 받지 않는다. 스크립트도 토큰을 파일, 로그, 출력에 남기지 않는다.

리허설(선택): 아무 페이지 콘솔에서 아래 한 줄을 실행하면 가짜 문자열 1505자가 클립보드에 복사된다. 이를 터미널 입력창에 붙여 넣어, 긴 글이 잘리지 않고 길이 1505로 읽히는지만 본다(JWT 형식이 아니라서 검사에서 길이만 표시하고 거절되는 것이 정상이다).

```js
(() => {
  const cp = copy;
  setTimeout(() => {
    cp("TEST-" + "x".repeat(1500));
    console.log("ok");
  }, 0);
})();
```

### 스니펫 A (권장): 새 토큰을 강제로 받는다

```js
(() => {
  const cp = copy;
  const fa = globalThis.firebase_auth;
  if (!fa || !fa.getAuth) {
    console.log("firebase_auth 전역 없음 → 스니펫 B");
    return "no-global";
  }
  const u = fa.getAuth().currentUser;
  if (!u) {
    console.log("로그인 안 됨");
    return "no-user";
  }
  u.getIdToken(true)
    .then((t) => {
      cp(t);
      const p = JSON.parse(
        atob(t.split(".")[1].replace(/-/g, "+").replace(/_/g, "/")),
      );
      console.log(
        "copied len",
        t.length,
        "min left",
        Math.round((p.exp * 1000 - Date.now()) / 60000),
        "aud",
        p.aud,
      );
    })
    .catch((e) => console.log("err", e.code || e.name));
  return "pending";
})();
```

### 스니펫 B (폴백): 브라우저 저장소에서 읽는다

A가 "firebase_auth 전역 없음"이라고 하면 쓴다. 새로 받는 것이 아니라 저장돼 있는 토큰을 읽으므로 남은 시간(min left)이 10분보다 짧으면 쓰지 않는다. 사이트를 새로 고쳐도 만료 직전에만 갱신되니, 시간이 지나 갱신된 뒤에 다시 실행한다.

```js
(() => {
  const cp = copy;
  const pick = (u) => {
    const t = u && u.stsTokenManager && u.stsTokenManager.accessToken;
    if (!t) {
      console.log("no user");
      return;
    }
    cp(t);
    console.log(
      "copied len",
      t.length,
      "min left",
      Math.round((u.stsTokenManager.expirationTime - Date.now()) / 60000),
    );
  };
  const fromLS = (why) => {
    console.log("idb 실패/없음:", why, "→ localStorage 확인");
    try {
      const k = Object.keys(localStorage).find((k) =>
        k.startsWith("firebase:authUser:"),
      );
      pick(k && JSON.parse(localStorage.getItem(k)));
    } catch (e) {
      console.log("ls err", e.name);
    }
  };
  let r;
  try {
    r = indexedDB.open("firebaseLocalStorageDb");
  } catch (e) {
    fromLS(e.name);
    return "pending";
  }
  r.onerror = () => fromLS("open error");
  r.onsuccess = () => {
    try {
      const q = r.result
        .transaction("firebaseLocalStorage", "readonly")
        .objectStore("firebaseLocalStorage")
        .getAll();
      q.onerror = () => fromLS("getAll error");
      q.onsuccess = () => {
        const v = q.result.find((x) =>
          String(x.fbase_key).startsWith("firebase:authUser:"),
        );
        if (v) pick(v.value);
        else fromLS("no record");
      };
    } catch (e) {
      fromLS(e.name);
    }
  };
  return "pending";
})();
```

## 실패했을 때

- 403: "App Check 강제 또는 보안 규칙 거부일 수 있다. 이 스크립트로는 더 진행할 수 없으니 그대로 알려 달라"가 나온다. 서버가 보낸 오류 본문이 함께 나오니 그대로 전달한다. 재시도하지 않는다.
- 401 또는 토큰 수명 부족: 토큰이 만료됐거나 무효이거나 남은 시간이 10분 미만이다. 새 토큰을 받아 처음부터 다시 실행한다. 받는 도중 남은 시간이 2분 미만이 되어도 멈춘다. 중간부터 이어 받는 기능은 없고, 실패하면 `raw/`에는 아무것도 남기지 않는다.
- "manifest.json이 이미 있다": 이미 한 번 받았다는 뜻이다. 정말 다시 받으려면 `--force`를 붙인다. 다 받은 뒤에야 옛 덤프를 바꾸니 실패해도 옛 덤프는 그대로다.
- 네트워크 오류, 429, 500, 502, 503, 504: 알아서 최대 6번까지 간격을 늘려 가며 다시 시도한 뒤 멈춘다.

## 확인되지 않은 것

실제 계정으로 돌려 본 적이 없다. 아래는 첫 실행에서 알게 된다.

- App Check가 Firestore에 강제돼 있는지. 강제돼 있으면 API 키·App Check 토큰 없이 보내는 이 스크립트는 403에서 막힌다.
- 스니펫 A의 `firebase_auth` 전역이 실제로 보이는지. 보이지 않으면 B를 쓴다.
- 실제 실행 시간과 문서 건수.
