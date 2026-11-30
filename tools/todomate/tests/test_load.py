"""load.py 테스트. 가짜 HTTP 서버(스레드)가 계약 4장 병합 규칙과 5장 login/push를 흉내 낸다.
실제 서버와 todo mate 서비스에는 요청하지 않는다. 비밀번호는 테스트 안의 가짜 값이다."""
import http.server
import io
import json
import shutil
import socket
import sys
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
TOOL_DIR = HERE.parent
sys.path.insert(0, str(TOOL_DIR))

import load  # noqa: E402
import transform  # noqa: E402
import uuid5  # noqa: E402

FIXTURES = HERE / "fixtures"
USERNAME = "fixture-user"
PASSWORD = "Zz9!fake-pw-for-tests"
TS = "2025-12-01T00:00:00.000Z"


# ---------------------------------------------------------------- 가짜 서버

class FakeServer:
    """계약 5장의 login/push와 4장의 병합을 구현한다. 테스트가 동작을 바꾸는 손잡이를 가진다."""

    def __init__(self):
        self.lock = threading.Lock()
        self.store = {}                 # (type, id) -> record
        self.seq = 0
        self.logins = 0
        self.tokens = set()
        self.push_attempts = 0          # 인증 검사 전에 센다
        self.push_sizes = []            # 인증을 통과한 push마다 레코드 수
        self.push_kinds = []            # 같은 push의 (카테고리 수, 할 일 수)
        self.push_overrides = {}        # push 시도 번호(1부터) -> (status, obj, headers)
        self.revoke_at = set()          # 이 시도 번호에서 모든 토큰을 무효로 한다(만료 흉내)
        self.always_401_on_push = False
        self.login_override = None      # (status, obj, headers)
        self.drop_result = False        # results에서 하나를 빼고 돌려준다
        self.mangle_response = None     # 200 응답 본문(dict)을 보내기 직전에 고치는 함수
        self.httpd = http.server.ThreadingHTTPServer(("127.0.0.1", 0), self._handler())
        self.thread = threading.Thread(target=self.httpd.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True)
        self.thread.start()
        self.url = "http://127.0.0.1:%d" % self.httpd.server_address[1]

    def close(self):
        self.httpd.shutdown()
        self.httpd.server_close()
        self.thread.join(5)

    def snapshot(self):
        return json.dumps([[list(k), v] for k, v in sorted(self.store.items())], sort_keys=True, ensure_ascii=False)

    @staticmethod
    def reply(h, status, obj=None, headers=None):
        if obj is None:
            body = b""
        elif isinstance(obj, bytes):
            body = obj
        else:
            body = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        h.send_response(status)
        for key, value in (headers or {}).items():
            h.send_header(key, value)
        if body:
            h.send_header("Content-Type", "application/json; charset=utf-8")
        h.send_header("Content-Length", str(len(body)))
        h.end_headers()
        h.wfile.write(body)

    def _handler(self):
        fake = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                raw = self.rfile.read(int(self.headers.get("Content-Length", "0")))
                if self.path == "/api/v1/auth/login":
                    fake.login(self, raw)
                elif self.path == "/api/v1/sync/push":
                    fake.push(self, raw)
                else:
                    fake.reply(self, 404)

        return Handler

    def login(self, h, raw):
        with self.lock:
            if self.login_override:
                status, obj, headers = self.login_override
                return self.reply(h, status, obj, headers)
            body = json.loads(raw)
            if body.get("username") != USERNAME or body.get("password") != PASSWORD:
                return self.reply(h, 401)
            self.logins += 1
            token = "token-%d" % self.logins
            self.tokens.add(token)
            self.reply(h, 200, {"accessToken": token, "refreshToken": "r", "accessExpiresAt": "2030-01-01T00:00:00.000Z"})

    def push(self, h, raw):
        with self.lock:
            self.push_attempts += 1
            if self.push_attempts in self.revoke_at:
                self.tokens.clear()
            auth = h.headers.get("Authorization", "")
            if self.always_401_on_push or not auth.startswith("Bearer ") or auth[7:] not in self.tokens:
                return self.reply(h, 401)
            changes = json.loads(raw)["changes"]
            kinds = (("categories", "category"), ("todos", "todo"), ("routines", "routine"),
                     ("routineSkips", "routineSkip"))
            total = sum(len(changes[k]) for k, _ in kinds)
            self.push_sizes.append(total)
            self.push_kinds.append((len(changes["categories"]), len(changes["todos"])))
            override = self.push_overrides.get(self.push_attempts)
            if override:
                status, obj, headers = override
                return self.reply(h, status, obj, headers)
            if total > 500:
                return self.reply(h, 400, {"error": "한 요청의 레코드 합계는 500개 이하"})
            results, rejected = [], []
            for key, kind in kinds:
                for record in changes[key]:
                    existing = self.store.get((kind, record["id"]))
                    if self.merge_applies(existing, record):
                        self.seq += 1
                        self.store[(kind, record["id"])] = record
                        status = "APPLIED"
                    else:
                        status = "IGNORED"
                        rejected.append(dict(existing, type=kind))
                    results.append({"type": kind, "id": record["id"], "status": status})
            if self.drop_result and results:
                results.pop()
            body = {"results": results, "rejected": rejected, "serverSeq": self.seq}
            if self.mangle_response:
                self.mangle_response(body)
            self.reply(h, 200, body)

    @staticmethod
    def merge_applies(existing, received):
        """계약 4장."""
        if existing is None:
            return True
        if existing["deletedAt"] is not None:
            return False
        if received["deletedAt"] is not None:
            return True
        return received["updatedAt"] > existing["updatedAt"]


# ---------------------------------------------------------------- 도구

def synthetic_changes(n_categories, n_todos):
    cats = [{
        "id": uuid5.uuid5_str("synthetic:category:%d" % i), "createdAt": TS, "updatedAt": TS, "deletedAt": None,
        "name": "카테고리 %d" % i, "color": "#F2C94C", "sortOrder": i,
    } for i in range(n_categories)]
    todos = [{
        "id": uuid5.uuid5_str("synthetic:todo:%d" % i), "createdAt": TS, "updatedAt": TS, "deletedAt": None,
        "date": "2025-12-01", "title": "할 일 %d" % i, "memo": None,
        "categoryId": cats[i % n_categories]["id"] if n_categories else None,
        "isDone": False, "doneAt": None, "sortOrder": i, "routineId": None,
    } for i in range(n_todos)]
    return {"categories": cats, "todos": todos, "routines": [], "routineSkips": []}


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def no_input(prompt=""):
    raise AssertionError("이 상황에서는 확인을 묻지 않아야 한다")


def no_password(prompt=""):
    raise AssertionError("이 상황에서는 비밀번호를 묻지 않아야 한다")


class LoadTestBase(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="todomate-load-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.out = self.tmp / "out"
        self.out.mkdir()
        self.fake = FakeServer()
        self.addCleanup(self.fake.close)

    def write_changes(self, changes):
        (self.out / "changes.json").write_text(json.dumps(changes, ensure_ascii=False, indent=2), "utf-8")

    def run_load(self, server=None, getpass_fn=None, input_fn=no_input, extra=()):
        argv = ["--server", server or self.fake.url, "--username", USERNAME, "--out", str(self.out)] + list(extra)
        out, err = io.StringIO(), io.StringIO()
        code = load.main(argv, stdout=out, stderr=err,
                         getpass_fn=getpass_fn or (lambda prompt="": PASSWORD), input_fn=input_fn)
        return code, out.getvalue(), err.getvalue()


# ---------------------------------------------------------------- 배치 나누기

class BatchTest(unittest.TestCase):
    def test_make_batches_sizes_and_order(self):
        for n_todos, expected in ((0, [1]), (499, [500]), (500, [500, 1]), (999, [500, 500]), (1000, [500, 500, 1])):
            changes = synthetic_changes(1, n_todos)
            batches = load.make_batches(changes)
            self.assertEqual([b["total"] for b in batches], expected, n_todos)
            sent = []
            for b in batches:
                self.assertEqual(sorted(b["changes"]), ["categories", "routineSkips", "routines", "todos"])
                sent += [r["id"] for r in b["changes"]["categories"]] + [r["id"] for r in b["changes"]["todos"]]
            self.assertEqual(sent, [r["id"] for r in changes["categories"]] + [r["id"] for r in changes["todos"]])

    def test_make_batches_empty(self):
        self.assertEqual(load.make_batches(synthetic_changes(0, 0)), [])

    def test_make_batches_ranges_are_contiguous(self):
        batches = load.make_batches(synthetic_changes(100, 1100))
        self.assertEqual([(b["first"], b["last"]) for b in batches], [(1, 500), (501, 1000), (1001, 1200)])


class InsecureRemoteTest(unittest.TestCase):
    def test_is_insecure_remote(self):
        for url, expected in (
            ("http://example.com", True),
            ("http://example.com:8080", True),
            ("http://192.168.0.5:8080", True),
            ("https://example.com", False),
            ("HTTPS://example.com", False),
            ("http://localhost:8080", False),
            ("http://127.0.0.1:8080", False),
            ("http://[::1]:8080", False),
        ):
            self.assertEqual(load.is_insecure_remote(url), expected, url)


# ---------------------------------------------------------------- 적재

class LoadTest(LoadTestBase):
    def test_load_batches_by_500(self):
        self.write_changes(synthetic_changes(100, 1100))
        code, out, err = self.run_load()
        self.assertEqual(code, 0, err)
        self.assertEqual(self.fake.push_sizes, [500, 500, 200])
        self.assertEqual(self.fake.push_kinds, [(100, 400), (0, 500), (0, 200)])   # 카테고리가 먼저
        self.assertEqual(len(self.fake.store), 1200)
        self.assertIn("APPLIED 1200", out)
        self.assertIn("IGNORED 0", out)

    def test_load_is_idempotent(self):
        self.write_changes(synthetic_changes(100, 1100))
        code, out, err = self.run_load()
        self.assertEqual(code, 0, err)
        stored, seq = self.fake.snapshot(), self.fake.seq
        self.assertEqual(len(self.fake.store), 1200)

        code, out, err = self.run_load()
        self.assertEqual(code, 0, err)
        self.assertEqual(len(self.fake.store), 1200)
        self.assertEqual(self.fake.snapshot(), stored)
        self.assertEqual(self.fake.seq, seq)             # APPLIED가 없으니 변경 번호도 그대로
        self.assertIn("APPLIED 0", out)
        self.assertIn("IGNORED 1200", out)

    def test_load_transform_output_end_to_end(self):
        for name, expected in (("basic", (5, 8)), ("tricky", (5, 16))):
            with self.subTest(name):
                self.fake.store.clear()
                changes, _ = transform.convert(FIXTURES / name)
                self.write_changes(changes)
                code, out, err = self.run_load()
                self.assertEqual(code, 0, err)
                self.assertEqual(len(changes["categories"]), expected[0])
                self.assertEqual(len(changes["todos"]), expected[1])
                for kind, key in (("category", "categories"), ("todo", "todos")):
                    for record in changes[key]:
                        self.assertEqual(self.fake.store[(kind, record["id"])], record)   # 한글·이모지까지 그대로
                self.assertEqual(len(self.fake.store), sum(expected))

    def test_dry_run_sends_nothing_and_asks_no_password(self):
        self.write_changes(synthetic_changes(100, 1100))
        code, out, err = self.run_load(getpass_fn=no_password, extra=["--dry-run"])
        self.assertEqual(code, 0, err)
        self.assertEqual(self.fake.logins, 0)
        self.assertEqual(self.fake.push_attempts, 0)
        self.assertIn("배치 3개", out)
        self.assertIn("1200", out)

    def test_empty_changes_connect_nowhere(self):
        self.write_changes(synthetic_changes(0, 0))
        code, out, err = self.run_load(getpass_fn=no_password)
        self.assertEqual(code, 0, err)
        self.assertIn("보낼 레코드가 없다", out)
        self.assertEqual(self.fake.push_attempts + self.fake.logins, 0)


class LoadFailureTest(LoadTestBase):
    def test_bad_request_shows_server_error_and_batch_range_then_stops(self):
        self.write_changes(synthetic_changes(100, 1100))
        self.fake.push_overrides[2] = (400, {"error": "todos[3].title: 길이 초과"}, None)
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_REJECTED)
        self.assertIn("todos[3].title: 길이 초과", err)
        self.assertIn("2/3", err)
        self.assertIn("501", err)
        self.assertIn("1000", err)
        self.assertIn("멱등", err)
        self.assertIn("하나도 저장되지 않았", err)                    # 400이면 그 배치는 통째로 저장되지 않는다(계약 5장)
        self.assertIn("종료 코드 %d" % load.EXIT_SERVER_DIFFERS, err)  # 앞 배치의 레코드를 바꾸면 다음 실행이 어떻게 끝나는지
        self.assertNotIn("처음부터 다시", err)                        # 옛 안내("고쳐서 처음부터 다시 돌려도 된다")는 사실과 맞지 않았다
        self.assertEqual(len(self.fake.push_sizes), 2)            # 세 번째 배치는 보내지 않았다
        self.assertEqual(len(self.fake.store), 500)

        # 다시 돌려도 안전하다: 이미 들어간 배치는 IGNORED, 나머지는 APPLIED
        self.fake.push_overrides.clear()
        code, out, err = self.run_load()
        self.assertEqual(code, 0, err)
        self.assertIn("IGNORED 500", out)
        self.assertIn("APPLIED 700", out)
        self.assertEqual(len(self.fake.store), 1200)

    def test_wrong_password_401(self):
        self.write_changes(synthetic_changes(1, 3))
        code, out, err = self.run_load(getpass_fn=lambda prompt="": "wrong-password-xyz")
        self.assertEqual(code, load.EXIT_AUTH)
        self.assertIn("401", err)
        self.assertIn("로그인", err)
        self.assertEqual(self.fake.push_attempts, 0)
        self.assertNotIn("wrong-password-xyz", out + err)

    def test_expired_token_logs_in_again_once(self):
        self.write_changes(synthetic_changes(100, 1100))
        self.fake.revoke_at = {2}                                  # 두 번째 배치에서 토큰이 만료된 것처럼
        code, out, err = self.run_load()
        self.assertEqual(code, 0, err)
        self.assertEqual(self.fake.logins, 2)
        self.assertEqual(self.fake.push_sizes, [500, 500, 200])
        self.assertEqual(len(self.fake.store), 1200)

    def test_push_401_after_relogin_stops(self):
        self.write_changes(synthetic_changes(1, 3))
        self.fake.always_401_on_push = True
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_AUTH)
        self.assertIn("401", err)
        self.assertEqual(self.fake.logins, 2)                      # 처음 한 번 + 다시 로그인 한 번

    def test_network_error(self):
        self.write_changes(synthetic_changes(1, 3))
        code, out, err = self.run_load(server="http://127.0.0.1:%d" % free_port())
        self.assertEqual(code, load.EXIT_NETWORK)
        self.assertIn("연결", err)
        self.assertNotIn(PASSWORD, out + err)

    def test_server_error_500(self):
        self.write_changes(synthetic_changes(1, 3))
        self.fake.push_overrides[1] = (500, {"error": "boom"}, None)
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_RESPONSE)
        self.assertIn("500", err)

    def test_redirect_is_not_followed(self):
        self.write_changes(synthetic_changes(1, 3))
        self.fake.login_override = (302, None, {"Location": "http://127.0.0.1:1/elsewhere"})
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_RESPONSE)
        self.assertIn("리다이렉트", err)
        self.assertEqual(self.fake.push_attempts, 0)

    def test_result_count_mismatch_stops(self):
        self.write_changes(synthetic_changes(1, 3))
        self.fake.drop_result = True
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_RESPONSE)
        self.assertIn("응답", err)

    def test_invalid_changes_are_rejected_before_connecting(self):
        changes = synthetic_changes(1, 3)
        changes["todos"][1]["title"] = ""
        changes["todos"][2]["title"] = "\ud800"                    # 짝 없는 서로게이트도 죽지 않고 거절
        (self.out / "changes.json").write_text(json.dumps(changes), "utf-8")      # ensure_ascii라 \ud800 이스케이프로 남는다
        code, out, err = self.run_load(getpass_fn=no_password)
        self.assertEqual(code, load.EXIT_INVALID)
        self.assertIn("title", err)
        self.assertEqual(self.fake.push_attempts + self.fake.logins, 0)

    def test_missing_changes_file(self):
        code, out, err = self.run_load(getpass_fn=no_password)
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertIn("changes.json", err)
        self.assertIn("transform.py", err)

    def test_malformed_changes_file(self):
        (self.out / "changes.json").write_text("{not json", "utf-8")
        code, out, err = self.run_load(getpass_fn=no_password)
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertIn("changes.json", err)

    def test_bad_server_url(self):
        self.write_changes(synthetic_changes(1, 1))
        for url in ("ftp://example.com", "not-a-url", "   "):
            code, out, err = self.run_load(server=url, getpass_fn=no_password)
            self.assertEqual(code, load.EXIT_INPUT, url)

    def test_empty_password_is_refused(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(getpass_fn=lambda prompt="": "")
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertEqual(self.fake.logins, 0)


class RejectedComparisonTest(LoadTestBase):
    """IGNORED가 곧 '같은 내용이 이미 있다'는 뜻은 아니다. rejected(서버가 유지한 레코드)를 보낸 레코드와 대조한다."""

    def first_load(self, changes):
        self.write_changes(changes)
        code, out, err = self.run_load()
        self.assertEqual(code, 0, err)
        self.assertEqual(self.fake.store[("todo", changes["todos"][0]["id"])], changes["todos"][0])

    def edit_server(self, kind, record_id, **fields):
        key = (kind, record_id)
        self.fake.store[key] = dict(self.fake.store[key], **fields)

    def test_identical_copy_on_the_server_is_a_quiet_idempotent_rerun(self):
        changes = synthetic_changes(2, 5)
        self.first_load(changes)
        code, out, err = self.run_load()
        self.assertEqual(code, 0, err)
        self.assertIn("IGNORED 7", out)
        self.assertIn("이미 같은 내용이 서버에 있다", out)
        self.assertNotIn("다른 내용", out + err)

    def test_server_keeping_newer_content_exits_with_the_new_code(self):
        changes = synthetic_changes(2, 5)
        self.first_load(changes)
        target = changes["todos"][3]["id"]
        self.edit_server("todo", target, title="서버에서 고친 제목", updatedAt="2026-06-01T00:00:00.000Z")
        before = self.fake.snapshot()

        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_SERVER_DIFFERS)
        self.assertEqual(load.EXIT_SERVER_DIFFERS, 9)
        self.assertIn("다른 내용", err)
        self.assertIn("1건", err)
        self.assertIn(target, err)
        self.assertIn("updatedAt", err)
        self.assertNotIn("이미 같은 내용이 서버에 있다", out + err)
        self.assertNotIn("서버에서 고친 제목", out + err)                   # 내용은 찍지 않고 id만 보인다
        self.assertIn("IGNORED 7", out)                                    # 셈은 그대로 보여 준다
        self.assertEqual(self.fake.snapshot(), before)                     # 서버 쪽은 그대로

    def test_server_side_deleted_record_is_different_too(self):
        changes = synthetic_changes(1, 3)
        self.first_load(changes)
        target = changes["todos"][1]["id"]
        self.edit_server("todo", target, deletedAt="2026-06-01T00:00:00.000Z")
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_SERVER_DIFFERS)
        self.assertIn(target, err)
        self.assertIn("삭제", err)

    def test_same_updated_at_but_edited_file_is_different(self):
        changes = synthetic_changes(1, 3)
        self.first_load(changes)
        changes["todos"][2]["title"] = "파일만 고쳤다(updatedAt은 그대로)"
        changes["categories"][0]["sortOrder"] = 99
        self.write_changes(changes)
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_SERVER_DIFFERS)
        self.assertIn("2건", err)
        self.assertIn(changes["todos"][2]["id"], err)
        self.assertIn(changes["categories"][0]["id"], err)

    def test_many_differences_show_the_count_and_a_sample_only(self):
        changes = synthetic_changes(1, 8)
        self.first_load(changes)
        for record in changes["todos"]:
            self.edit_server("todo", record["id"], memo="서버 메모", updatedAt="2026-06-01T00:00:00.000Z")
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_SERVER_DIFFERS)
        self.assertIn("8건", err)
        shown = [r["id"] for r in changes["todos"] if r["id"] in err]
        self.assertEqual(len(shown), load.SAMPLE_LIMIT)
        self.assertIn("외 3건", err)

    def test_applied_records_in_the_same_run_still_land(self):
        changes = synthetic_changes(1, 3)
        self.first_load(changes)
        self.edit_server("todo", changes["todos"][0]["id"], title="서버 쪽", updatedAt="2026-06-01T00:00:00.000Z")
        extra = synthetic_changes(1, 5)["todos"][3:]                       # 새 id 두 개
        changes["todos"] += extra
        self.write_changes(changes)
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_SERVER_DIFFERS)
        self.assertIn("APPLIED 2", out)
        for record in extra:
            self.assertEqual(self.fake.store[("todo", record["id"])], record)

    def test_every_batch_is_sent_before_the_difference_is_reported(self):
        changes = synthetic_changes(100, 1100)
        self.first_load(changes)
        self.edit_server("category", changes["categories"][0]["id"], name="서버 이름", updatedAt="2026-06-01T00:00:00.000Z")
        pushes_before = len(self.fake.push_sizes)
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_SERVER_DIFFERS)
        self.assertEqual(len(self.fake.push_sizes) - pushes_before, 3)        # 첫 배치의 차이가 뒤 배치를 막지 않는다
        self.assertIn("1건", err)

    def test_malformed_rejected_is_an_unexpected_response(self):
        changes = synthetic_changes(1, 3)
        self.first_load(changes)
        some_todo = changes["todos"][0]["id"]

        def drop_key(body):
            del body["rejected"]

        def null_value(body):
            body["rejected"] = None

        def not_a_list(body):
            body["rejected"] = {"todo": some_todo}

        def one_missing(body):
            body["rejected"].pop()

        def duplicate(body):
            body["rejected"].append(dict(body["rejected"][0]))

        def stranger(body):
            body["rejected"][0]["id"] = "00000000-0000-5000-8000-000000000000"

        def not_an_object(body):
            body["rejected"][0] = "todo:" + some_todo

        def no_type(body):
            del body["rejected"][0]["type"]

        cases = (("키 없음", drop_key), ("null", null_value), ("목록이 아님", not_a_list), ("하나 빠짐", one_missing),
                 ("중복", duplicate), ("보낸 적 없는 레코드", stranger), ("객체가 아님", not_an_object), ("type 없음", no_type))
        for name, mangle in cases:
            with self.subTest(name):
                self.fake.mangle_response = mangle
                code, out, err = self.run_load()
                self.assertEqual(code, load.EXIT_RESPONSE, err)
                self.assertIn("rejected", err)
                self.assertNotIn("이미 같은 내용이 서버에 있다", out)

    def test_missing_rejected_is_fine_when_nothing_was_ignored(self):
        self.write_changes(synthetic_changes(1, 3))
        self.fake.mangle_response = lambda body: body.pop("rejected")
        code, out, err = self.run_load()
        self.assertEqual(code, 0, err)
        self.assertIn("APPLIED 4", out)

    def test_extra_keys_in_rejected_entries_other_than_type_count_as_different(self):
        changes = synthetic_changes(1, 3)
        self.first_load(changes)

        def add_key(body):
            body["rejected"][0]["serverOnly"] = 1
        self.fake.mangle_response = add_key
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_SERVER_DIFFERS)
        self.assertIn("1건", err)

    def test_boolean_is_not_confused_with_integer(self):
        changes = synthetic_changes(1, 3)
        self.first_load(changes)
        self.edit_server("todo", changes["todos"][0]["id"], isDone=0)       # False == 0 이지만 같은 값이 아니다
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_SERVER_DIFFERS)


class ServerAddressTest(LoadTestBase):
    def test_server_with_a_path_is_refused_before_the_password(self):
        self.write_changes(synthetic_changes(1, 1))
        for suffix in ("/api", "/api/v1/sync/push", "/todo/", "//", "?x=1", "#frag", "/;a=b"):
            with self.subTest(suffix):
                code, out, err = self.run_load(server=self.fake.url + suffix, getpass_fn=no_password, input_fn=no_input)
                self.assertEqual(code, load.EXIT_INPUT)
                self.assertIn("경로", err)
                self.assertIn("/api/v1", err)                             # 왜 안 되는지(뒤에 그대로 이어 붙인다)를 말해 준다
                self.assertEqual(self.fake.logins + self.fake.push_attempts, 0)

    def test_dry_run_refuses_a_path_too(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(server=self.fake.url + "/api", extra=["--dry-run"], getpass_fn=no_password)
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertNotIn("--dry-run: 아무것도", out)

    def test_plain_http_confirmation_is_not_asked_for_a_refused_address(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(server="http://example.invalid/api", getpass_fn=no_password, input_fn=no_input)
        self.assertEqual(code, load.EXIT_INPUT)

    def test_bare_address_with_or_without_trailing_slash_works(self):
        self.write_changes(synthetic_changes(1, 1))
        for suffix in ("", "/"):
            with self.subTest(suffix):
                self.fake.store.clear()
                code, out, err = self.run_load(server=self.fake.url + suffix)
                self.assertEqual(code, 0, err)
                self.assertEqual(len(self.fake.store), 2)


class ConfirmationTest(LoadTestBase):
    def test_plain_http_remote_asks_before_the_password(self):
        self.write_changes(synthetic_changes(1, 1))
        calls = []

        def answer_no(prompt=""):
            calls.append("input")
            return "n"

        code, out, err = self.run_load(server="http://example.invalid", getpass_fn=no_password, input_fn=answer_no)
        self.assertEqual(code, load.EXIT_DECLINED)
        self.assertEqual(calls, ["input"])
        self.assertIn("https", out + err)

    def test_plain_http_remote_non_interactive_is_declined(self):
        self.write_changes(synthetic_changes(1, 1))

        def eof(prompt=""):
            raise EOFError

        code, out, err = self.run_load(server="http://example.invalid", getpass_fn=no_password, input_fn=eof)
        self.assertEqual(code, load.EXIT_DECLINED)

    def test_plain_http_remote_proceeds_after_yes(self):
        self.write_changes(synthetic_changes(1, 1))
        calls = []

        def answer_yes(prompt=""):
            calls.append("input")
            return "yes"

        def password(prompt=""):
            calls.append("getpass")
            return PASSWORD

        with mock.patch.object(load, "is_insecure_remote", return_value=True):
            code, out, err = self.run_load(getpass_fn=password, input_fn=answer_yes)
        self.assertEqual(code, 0, err)
        self.assertEqual(calls, ["input", "getpass"])              # 확인이 먼저, 비밀번호는 그 다음
        self.assertEqual(len(self.fake.store), 2)

    def test_loopback_and_https_never_ask(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(input_fn=no_input)          # 127.0.0.1은 http여도 묻지 않는다
        self.assertEqual(code, 0, err)


class SecretTest(LoadTestBase):
    def test_password_never_appears_in_output_or_files(self):
        scenarios = []
        changes = synthetic_changes(100, 1100)

        def scenario(name, prepare=None, **kw):
            self.fake.store.clear()
            self.fake.push_overrides.clear()
            self.fake.login_override = None
            self.fake.always_401_on_push = False
            self.fake.drop_result = False
            if prepare:
                prepare()
            self.write_changes(changes)
            code, out, err = self.run_load(**kw)
            scenarios.append((name, code, out + err))

        scenario("성공")
        scenario("서버가 비밀번호를 되돌려 보내는 400",
                 lambda: self.fake.push_overrides.update({self.fake.push_attempts + 1: (400, {"error": "echo " + PASSWORD}, None)}))
        scenario("본문이 JSON이 아닌 500",
                 lambda: self.fake.push_overrides.update({self.fake.push_attempts + 1: (500, ("oops " + PASSWORD).encode(), None)}))
        scenario("로그인 500 (비밀번호를 되돌려 보냄)",
                 lambda: setattr(self.fake, "login_override", (500, {"error": PASSWORD}, None)))
        scenario("네트워크 오류", server="http://127.0.0.1:%d" % free_port())
        scenario("푸시 401", lambda: setattr(self.fake, "always_401_on_push", True))

        for name, code, text in scenarios:
            self.assertNotIn(PASSWORD, text, name)
        by_name = {name: (code, text) for name, code, text in scenarios}
        self.assertEqual(by_name["성공"][0], 0)
        self.assertIn("***", by_name["서버가 비밀번호를 되돌려 보내는 400"][1])        # 지워서 보여 준다
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), ["changes.json"])  # load는 아무것도 쓰지 않는다

    def test_unexpected_exception_prints_only_its_type(self):
        self.write_changes(synthetic_changes(1, 1))
        with mock.patch.object(load, "push_all", side_effect=RuntimeError("boom " + PASSWORD)):
            code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_INTERNAL)
        self.assertIn("RuntimeError", err)
        self.assertNotIn(PASSWORD, out + err)
        self.assertNotIn("boom", out + err)


if __name__ == "__main__":
    unittest.main()
