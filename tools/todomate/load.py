#!/usr/bin/env python3
"""transform.py가 만든 changes.json을 자기 서버에 올린다(일회성 이전의 마지막 단계).

사용법: python3 tools/todomate/load.py --server URL --username NAME [--out DIR] [--dry-run]

- 비밀번호는 getpass로만 받는다. 파일·로그·예외 메시지에 남기지 않고, 서버가 되돌려 준 글에 섞여 있으면 *** 로 가린다.
  토큰도 저장하지 않는다(실행 중 메모리에만 둔다).
- 레코드는 카테고리 -> 할 일 순서로 한 요청에 합계 500건 이하로 나눠 /api/v1/sync/push로 보낸다.
- 같은 파일을 다시 올려도 서버가 전부 IGNORED로 답한다(계약 4장). 파일을 그대로 두면 중간에 실패해도 처음부터 다시 돌리면 된다.
- IGNORED는 "같은 내용이 이미 있다"가 아니라 "서버가 자기 것을 유지했다"는 뜻이다. 응답의 rejected(서버가 유지한 레코드)를
  보낸 레코드와 (type, id)로 맞춰 비교하고, 내용이 다르면 건수와 id 일부를 보이고 종료 코드 9로 끝낸다.
- URL이 https가 아니고 localhost/127.0.0.1/::1도 아니면 비밀번호를 묻기 전에 확인을 받는다.
- 전송 전에 transform.validate_changes로 계약 형식을 다시 검사한다. 어긋나면 서버에 접속하지 않는다.
- 리다이렉트는 따라가지 않는다(비밀번호와 토큰이 다른 주소로 가는 것을 막는다).

종료 코드: 0 성공 / 1 확인에서 거절 / 2 입력·인자 문제 / 3 changes.json이 계약 위반 / 4 서버가 400으로 거절 /
5 인증 실패(401) / 6 네트워크 오류 / 7 예상 밖의 응답 / 8 내부 오류 / 9 서버가 보낸 것과 다른 내용을 유지했다
"""
import argparse
import getpass
import http.client
import json
import sys
import traceback
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

import transform

BATCH_SIZE = 500                      # 계약 5장: 한 요청의 레코드 합계 상한
TIMEOUT = 60
LOOPBACK_HOSTS = frozenset({"localhost", "127.0.0.1", "::1"})
KINDS = (("categories", "category"), ("todos", "todo"), ("routines", "routine"), ("routineSkips", "routineSkip"))
KIND_LABEL = {"category": "카테고리", "todo": "할 일", "routine": "루틴", "routineSkip": "루틴 건너뜀"}
ERROR_TEXT_LIMIT = 500
SAMPLE_LIMIT = 5                      # 서버가 다른 내용을 유지한 레코드는 id를 이만큼만 보인다

EXIT_OK = 0
EXIT_DECLINED = 1
EXIT_INPUT = 2
EXIT_INVALID = 3
EXIT_REJECTED = 4
EXIT_AUTH = 5
EXIT_NETWORK = 6
EXIT_RESPONSE = 7
EXIT_INTERNAL = 8
EXIT_SERVER_DIFFERS = 9


class LoadError(Exception):
    """사람이 읽을 메시지와 종료 코드. 메시지에는 비밀번호를 넣지 않는다."""

    def __init__(self, message, code):
        super().__init__(message)
        self.code = code


class ServerRejected(Exception):
    """push가 400. 서버의 error 본문(가린 것)을 들고 간다."""

    def __init__(self, text):
        super().__init__(text)
        self.text = text


# ------------------------------------------------------------------ 주소

def is_insecure_remote(url):
    """https가 아니면서 자기 컴퓨터(localhost/127.0.0.1/::1)도 아닌 주소."""
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme.lower() == "https":
        return False
    return (parsed.hostname or "").lower() not in LOOPBACK_HOSTS


def parse_server(url):
    text = (url or "").strip()
    try:
        parsed = urllib.parse.urlparse(text)
        parsed.port                                   # 포트가 숫자가 아니면 ValueError
    except ValueError:
        parsed = None
    if parsed is None or parsed.scheme.lower() not in ("http", "https") or not parsed.hostname:
        raise LoadError("--server는 http:// 또는 https://로 시작하는 서버 주소여야 한다 (예: https://todo.example.com)", EXIT_INPUT)
    if parsed.username or parsed.password:
        raise LoadError("--server 주소에 계정 정보를 넣지 마라. 비밀번호는 실행 중에 입력한다", EXIT_INPUT)
    if parsed.path not in ("", "/") or parsed.params or parsed.query or parsed.fragment or "?" in text or "#" in text:
        # 요청 주소를 서버 주소 뒤에 /api/v1/...을 그대로 이어 붙여 만들기 때문에, 경로가 있으면 엉뚱한 주소로 비밀번호를 보내게 된다
        raise LoadError("--server에는 경로·쿼리·#을 넣지 마라. 서버 주소 뒤에 /api/v1/...을 그대로 이어 붙여 요청하므로 "
                        "주소만 적는다 (예: https://todo.example.com)", EXIT_INPUT)
    return text.rstrip("/")


# ------------------------------------------------------------------ 입력 읽기와 배치

def read_changes(out_dir):
    path = Path(out_dir) / "changes.json"
    try:
        text = path.read_text("utf-8")
    except FileNotFoundError:
        raise LoadError("%s가 없다. 먼저 python3 tools/todomate/transform.py를 실행하라" % path, EXIT_INPUT)
    except (OSError, UnicodeDecodeError) as e:
        raise LoadError("%s를 읽지 못했다: %s" % (path, type(e).__name__), EXIT_INPUT)
    try:
        return json.loads(text)
    except json.JSONDecodeError as e:
        raise LoadError("%s가 올바른 JSON이 아니다(%d행 %d열). transform.py를 다시 실행하라" % (path, e.lineno, e.colno), EXIT_INPUT)


def make_batches(changes, size=BATCH_SIZE):
    """카테고리 -> 할 일 -> 루틴 -> 루틴 건너뜀 순서로 size건씩 나눈다.

    batch = {"changes": {네 키}, "total", "first", "last"(전체 순번 1부터), "counts": {type: n}}
    """
    flat = [(kind, record) for key, kind in KINDS for record in changes[key]]
    batches = []
    for start in range(0, len(flat), size):
        chunk = flat[start:start + size]
        body = {key: [] for key, _ in KINDS}
        counts = {kind: 0 for _, kind in KINDS}
        key_of = {kind: key for key, kind in KINDS}
        for kind, record in chunk:
            body[key_of[kind]].append(record)
            counts[kind] += 1
        batches.append({"changes": body, "total": len(chunk), "first": start + 1, "last": start + len(chunk),
                        "counts": counts})
    return batches


def describe_counts(counts):
    parts = ["%s %d건" % (KIND_LABEL[kind], counts[kind]) for _, kind in KINDS if counts.get(kind)]
    return ", ".join(parts) if parts else "없음"


# ------------------------------------------------------------------ HTTP

class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class Session:
    """로그인과 push. 비밀번호와 토큰은 이 객체의 메모리에만 있다."""

    def __init__(self, base, username, password):
        self.base = base
        self.username = username
        self._password = password
        self.token = None
        handlers = [_NoRedirect()]
        if (urllib.parse.urlparse(base).hostname or "").lower() in LOOPBACK_HOSTS:
            handlers.append(urllib.request.ProxyHandler({}))      # 자기 컴퓨터로 가는 요청은 프록시를 거치지 않는다
        self.opener = urllib.request.build_opener(*handlers)

    def redact(self, text):
        return text.replace(self._password, "***") if self._password else text

    def _fail(self, message, code):
        return LoadError(self.redact(message), code)

    def _post(self, path, obj, token=None, ascii_only=False):
        data = json.dumps(obj, ensure_ascii=ascii_only).encode("utf-8")
        headers = {"Content-Type": "application/json; charset=utf-8", "Accept": "application/json"}
        if token:
            headers["Authorization"] = "Bearer " + token
        request = urllib.request.Request(self.base + path, data=data, headers=headers, method="POST")
        try:
            with self.opener.open(request, timeout=TIMEOUT) as response:
                return response.status, response.read()
        except urllib.error.HTTPError as e:
            try:
                body = e.read()
            except (OSError, http.client.HTTPException):
                body = b""
            finally:
                e.close()
            return e.code, body
        except (urllib.error.URLError, OSError, http.client.HTTPException) as e:
            reason = getattr(e, "reason", None) or e
            raise self._fail("서버에 연결하지 못했다(%s): %s: %s" % (self.base, type(reason).__name__, reason), EXIT_NETWORK)

    def _error_text(self, body):
        text = body.decode("utf-8", "replace").strip()
        try:
            parsed = json.loads(text)
            if isinstance(parsed, dict) and isinstance(parsed.get("error"), str):
                text = parsed["error"]
        except ValueError:
            pass
        text = self.redact(text)
        return text if len(text) <= ERROR_TEXT_LIMIT else text[:ERROR_TEXT_LIMIT] + "..."

    def _unexpected(self, what, status, body):
        if 300 <= status < 400:
            return self._fail("서버가 리다이렉트(HTTP %d)로 응답했다. 따라가지 않는다(비밀번호와 토큰이 다른 주소로 가는 것을 막는다). "
                              "--server 주소(http/https, 포트)를 확인하라" % status, EXIT_RESPONSE)
        detail = self._error_text(body)
        return self._fail("%s에 서버가 예상 밖의 응답을 했다: HTTP %d%s" % (what, status, (" " + detail) if detail else ""),
                          EXIT_RESPONSE)

    def _json(self, body, what):
        try:
            return json.loads(body.decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            raise self._fail("%s 응답이 JSON이 아니다" % what, EXIT_RESPONSE) from None

    def login(self):
        status, body = self._post("/api/v1/auth/login", {"username": self.username, "password": self._password},
                                  ascii_only=True)
        if status == 401:
            raise self._fail("로그인 실패(401): 계정 이름이나 비밀번호가 서버와 맞지 않는다", EXIT_AUTH)
        if status != 200:
            raise self._unexpected("로그인", status, body)
        data = self._json(body, "로그인")
        token = data.get("accessToken") if isinstance(data, dict) else None
        if not isinstance(token, str) or not token:
            raise self._fail("로그인 응답에 accessToken이 없다", EXIT_RESPONSE)
        self.token = token

    def push(self, changes):
        """한 배치를 보내 응답(dict)을 돌려준다. 401이면(액세스 토큰 수명 15분) 한 번만 다시 로그인해 재시도한다."""
        for attempt in (1, 2):
            if self.token is None:
                self.login()
            status, body = self._post("/api/v1/sync/push", {"changes": changes}, token=self.token)
            if status == 401 and attempt == 1:
                self.token = None
                continue
            break
        if status == 401:
            raise self._fail("인증 실패(401): 다시 로그인한 뒤에도 push가 401이다", EXIT_AUTH)
        if status == 400:
            raise ServerRejected(self._error_text(body))
        if status != 200:
            raise self._unexpected("push", status, body)
        data = self._json(body, "push")
        if not isinstance(data, dict) or not isinstance(data.get("results"), list):
            raise self._fail("push 응답에 results가 없다", EXIT_RESPONSE)
        return data


def same_json(a, b):
    """JSON 값이 같은지. 파이썬의 False == 0 같은 일치는 같은 값으로 치지 않는다."""
    if isinstance(a, bool) or isinstance(b, bool):
        return isinstance(a, bool) and isinstance(b, bool) and a == b
    if isinstance(a, dict):
        return isinstance(b, dict) and a.keys() == b.keys() and all(same_json(a[k], b[k]) for k in a)
    if isinstance(a, list):
        return isinstance(b, list) and len(a) == len(b) and all(same_json(x, y) for x, y in zip(a, b))
    return a == b


def count_results(batch, data):
    """보낸 레코드와 results가 (type, id)로 빠짐없이 대응하는지 확인하고 (APPLIED, IGNORED, 서버가 다른 내용을 유지한 목록)을 센다.

    IGNORED마다 rejected에 서버가 유지한 레코드가 하나씩 있어야 한다(계약 5장). type만 빼고 보낸 레코드와 같으면 같은 내용이다.
    목록의 원소는 (type, id, 서버 쪽이 삭제된 상태인가).
    """
    sent = {(kind, record["id"]): record for key, kind in KINDS for record in batch["changes"][key]}
    got, ignored_keys, applied = set(), set(), 0
    for item in data["results"]:
        if not isinstance(item, dict) or item.get("status") not in ("APPLIED", "IGNORED"):
            raise LoadError("push 응답의 results 항목이 올바르지 않다", EXIT_RESPONSE)
        key = (item.get("type"), item.get("id"))
        got.add(key)
        if item["status"] == "APPLIED":
            applied += 1
        else:
            ignored_keys.add(key)
    if len(data["results"]) != batch["total"] or got != set(sent):
        raise LoadError("push 응답의 results(%d건)가 보낸 레코드(%d건)와 대응하지 않는다" % (len(data["results"]), batch["total"]),
                        EXIT_RESPONSE)

    rejected = data.get("rejected")
    if rejected is None and not ignored_keys:
        rejected = []
    if not isinstance(rejected, list):
        raise LoadError("push 응답의 rejected가 없거나 목록이 아니다(IGNORED %d건)" % len(ignored_keys), EXIT_RESPONSE)
    differs, seen = [], set()
    for entry in rejected:
        key = (entry.get("type"), entry.get("id")) if isinstance(entry, dict) else None
        if key not in ignored_keys or key in seen:
            raise LoadError("push 응답의 rejected가 IGNORED 결과와 대응하지 않는다(rejected %d건, IGNORED %d건)" % (
                len(rejected), len(ignored_keys)), EXIT_RESPONSE)
        seen.add(key)
        kept = {k: v for k, v in entry.items() if k != "type"}
        if not same_json(kept, sent[key]):
            differs.append((key[0], key[1], kept.get("deletedAt") is not None and sent[key].get("deletedAt") is None))
    if len(seen) != len(ignored_keys):
        raise LoadError("push 응답의 rejected가 IGNORED 결과와 대응하지 않는다(rejected %d건, IGNORED %d건)" % (
            len(rejected), len(ignored_keys)), EXIT_RESPONSE)
    return applied, len(ignored_keys), differs


def push_all(session, batches, say):
    """배치를 차례로 보낸다. APPLIED/IGNORED를 합산하고, 서버가 다른 내용을 유지한 레코드(differs)를 모아 dict로 돌려준다.

    차이가 있어도 뒤 배치는 계속 보낸다(서버 상태에는 영향이 없고, 한 번에 전체 차이를 알려 줄 수 있다).
    """
    applied = ignored = sent = 0
    differs = []
    server_seq = None
    n = len(batches)
    for index, batch in enumerate(batches, 1):
        where = "배치 %d/%d (전체 %d~%d번째 레코드: %s)" % (index, n, batch["first"], batch["last"], describe_counts(batch["counts"]))
        note = "%s에서 멈췄다. 뒤 배치는 보내지 않았다. 이미 보낸 배치는 멱등이라 같은 명령을 다시 실행해도 안전하다." % where
        try:
            data = session.push(batch["changes"])
            a, b, d = count_results(batch, data)
        except ServerRejected as e:
            # 계약 5장: 한 건이라도 형식이 틀리면 요청 전체가 400이고 아무것도 저장되지 않는다. 앞 배치는 이미 서버에 있다.
            raise LoadError("서버가 400으로 거절했다: %s\n%s\n이 배치는 하나도 저장되지 않았다. 이번 배치의 레코드를 고친 뒤 같은 명령을 다시 실행하면 "
                            "앞 배치는 같은 내용이라 IGNORED로 지나간다. 앞 배치에 들어간 레코드를 고쳤다면 서버가 옛 내용을 유지해 "
                            "종료 코드 %d로 끝난다." % (e.text, note, EXIT_SERVER_DIFFERS), EXIT_REJECTED) from None
        except LoadError as e:
            raise LoadError("%s\n%s" % (e, note), e.code) from None
        applied += a
        ignored += b
        differs.extend(d)
        sent += batch["total"]
        if isinstance(data.get("serverSeq"), int):
            server_seq = data["serverSeq"]
        say("%s: APPLIED %d, IGNORED %d" % (where, a, b))
    return {"batches": n, "sent": sent, "applied": applied, "ignored": ignored, "serverSeq": server_seq, "differs": differs}


def report_differences(differs, stderr):
    """서버가 보낸 것과 다른 내용을 유지한 레코드의 건수와 id 일부. 내용은 찍지 않는다."""
    print("서버가 다른 내용을 유지했다: %d건. 서버 쪽이 같거나 더 새로운 updatedAt을 갖고 있거나 삭제된 상태다. "
          "이 레코드들은 올린 파일의 내용이 서버에 반영되지 않았다." % len(differs), file=stderr)
    for kind, record_id, server_deleted in differs[:SAMPLE_LIMIT]:
        print("  %s %s%s" % (KIND_LABEL[kind], record_id, " (서버에서 삭제된 상태)" if server_deleted else ""), file=stderr)
    if len(differs) > SAMPLE_LIMIT:
        print("  ... 외 %d건" % (len(differs) - SAMPLE_LIMIT), file=stderr)


# ------------------------------------------------------------------ 실행

def confirm_plain_http(server, stdout, stderr, input_fn):
    print("경고: 서버 주소가 https가 아니다(%s). 비밀번호와 데이터가 암호화되지 않은 채 네트워크로 나간다." % server, file=stderr)
    try:
        answer = input_fn("그래도 계속하려면 yes를 입력: ")
    except EOFError:
        answer = ""
    if answer.strip().lower() != "yes":
        raise LoadError("확인을 받지 못해 아무것도 보내지 않았다(비밀번호도 묻지 않았다).", EXIT_DECLINED)


def run(args, stdout, stderr, getpass_fn, input_fn):
    say = lambda text: print(text, file=stdout)
    server = parse_server(args.server)
    out_dir = Path(args.out)
    changes = read_changes(out_dir)
    problems = transform.validate_changes(changes)
    if problems:
        print("changes.json이 계약 형식을 어긴다(%d건). 서버에 접속하지 않았다. transform.py를 다시 실행하라." % len(problems), file=stderr)
        for problem in problems[:10]:
            print("  " + problem, file=stderr)
        if len(problems) > 10:
            print("  ... 외 %d건" % (len(problems) - 10), file=stderr)
        return EXIT_INVALID

    batches = make_batches(changes)
    total = sum(b["total"] for b in batches)
    if not total:
        say("보낼 레코드가 없다. 아무것도 보내지 않았다.")
        return EXIT_OK
    say("서버: %s" % server)
    say("파일: %s" % (out_dir / "changes.json"))
    say("레코드: 카테고리 %d건, 할 일 %d건 (합계 %d건) -> 배치 %d개(배치당 최대 %d건)" % (
        len(changes["categories"]), len(changes["todos"]), total, len(batches), BATCH_SIZE))
    if args.dry_run:
        say("--dry-run: 아무것도 보내지 않았다.")
        return EXIT_OK

    if is_insecure_remote(server):
        confirm_plain_http(server, stdout, stderr, input_fn)
    password = getpass_fn("비밀번호: ")
    if not password:
        raise LoadError("비밀번호가 비어 있다. 아무것도 보내지 않았다.", EXIT_INPUT)

    session = Session(server, args.username, password)
    session.login()
    say("로그인했다.")
    summary = push_all(session, batches, say)
    say("완료: 배치 %d개, 보낸 레코드 %d건 -> APPLIED %d건, IGNORED %d건 (serverSeq %s)" % (
        summary["batches"], summary["sent"], summary["applied"], summary["ignored"], summary["serverSeq"]))
    if summary["differs"]:
        report_differences(summary["differs"], stderr)
        return EXIT_SERVER_DIFFERS
    if summary["ignored"] == summary["sent"]:
        say("전부 IGNORED: 이미 같은 내용이 서버에 있다(다시 올려도 바뀌는 것이 없다).")
    return EXIT_OK


def main(argv=None, stdout=None, stderr=None, getpass_fn=None, input_fn=None):
    stdout = stdout or sys.stdout
    stderr = stderr or sys.stderr
    for stream in (stdout, stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(errors="replace")
    here = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description="changes.json을 자기 서버에 올린다(일회성 이전). 비밀번호는 실행 중에 입력한다.")
    parser.add_argument("--server", required=True, help="서버 주소 (예: https://todo.example.com)")
    parser.add_argument("--username", required=True, help="서버 계정 이름")
    parser.add_argument("--out", default=str(here / "out"), help="transform.py가 만든 changes.json이 있는 폴더 (기본 tools/todomate/out)")
    parser.add_argument("--dry-run", action="store_true", help="검사와 배치 계획만 보여 주고 아무것도 보내지 않는다")
    args = parser.parse_args(argv)
    try:
        return run(args, stdout, stderr, getpass_fn or getpass.getpass, input_fn or input)
    except LoadError as e:
        print(str(e), file=stderr)
        return e.code
    except KeyboardInterrupt:
        print("중단했다. 이미 보낸 배치는 멱등이라 같은 명령을 다시 실행해도 안전하다.", file=stderr)
        return 130
    except Exception as e:                          # 예외 메시지에 비밀번호나 데이터가 섞일 수 있어 종류와 위치만 보인다
        frame = traceback.extract_tb(e.__traceback__)[-1]
        print("내부 오류: %s (%s:%d %s). 메시지는 비밀번호 보호를 위해 출력하지 않는다." % (
            type(e).__name__, Path(frame.filename).name, frame.lineno, frame.name), file=stderr)
        return EXIT_INTERNAL


if __name__ == "__main__":
    sys.exit(main())
