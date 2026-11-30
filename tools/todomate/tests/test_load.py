"""load.py 테스트. 가짜 HTTP 서버(스레드)가 계약 4장 병합 규칙과 5장 push(Authorization: Bearer 고정 키)를 흉내 낸다.
실제 서버와 todo mate 서비스에는 요청하지 않는다. 키는 테스트 안의 가짜 값이다."""
import contextlib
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
KEY = "test-key-not-a-real-secret-000000000000"
TS = "2025-12-01T00:00:00.000Z"


# ---------------------------------------------------------------- 가짜 서버

class FakeServer:
    """계약 5장의 push(Authorization: Bearer 고정 키)와 4장의 병합을 구현한다. 테스트가 동작을 바꾸는 손잡이를 가진다."""

    def __init__(self):
        self.lock = threading.Lock()
        self.store = {}                 # (type, id) -> record
        self.seq = 0
        self.requests = []              # 받은 요청마다 (경로, Authorization 헤더). 인증 검사 전에 쌓는다
        self.push_attempts = 0          # 인증 검사 전에 센다
        self.push_sizes = []            # 인증을 통과한 push마다 레코드 수
        self.push_kinds = []            # 같은 push의 (카테고리 수, 할 일 수)
        self.push_overrides = {}        # push 시도 번호(1부터) -> (status, obj, headers). 인증을 통과한 뒤에 적용한다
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
                fake.requests.append((self.path, self.headers.get("Authorization", "")))
                if self.path == "/api/v1/sync/push":
                    fake.push(self, raw)
                else:
                    fake.reply(self, 404)

        return Handler

    def push(self, h, raw):
        with self.lock:
            self.push_attempts += 1
            if h.headers.get("Authorization", "") != "Bearer " + KEY:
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


def no_key(prompt=""):
    raise AssertionError("이 상황에서는 서버 키를 묻지 않아야 한다")


def at_terminal():
    return True


def not_at_terminal():
    return False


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

    def run_load(self, server=None, getpass_fn=None, input_fn=no_input, extra=(), isatty_fn=at_terminal):
        argv = ["--server", server or self.fake.url, "--out", str(self.out)] + list(extra)
        out, err = io.StringIO(), io.StringIO()
        code = load.main(argv, stdout=out, stderr=err,
                         getpass_fn=getpass_fn or (lambda prompt="": KEY), input_fn=input_fn, isatty_fn=isatty_fn)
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

    def test_dry_run_sends_nothing_and_asks_no_key(self):
        self.write_changes(synthetic_changes(100, 1100))
        code, out, err = self.run_load(getpass_fn=no_key, extra=["--dry-run"])
        self.assertEqual(code, 0, err)
        self.assertEqual(self.fake.requests, [])
        self.assertEqual(self.fake.push_attempts, 0)
        self.assertIn("배치 3개", out)
        self.assertIn("1200", out)

    def test_empty_changes_connect_nowhere(self):
        self.write_changes(synthetic_changes(0, 0))
        code, out, err = self.run_load(getpass_fn=no_key)
        self.assertEqual(code, 0, err)
        self.assertIn("보낼 레코드가 없다", out)
        self.assertEqual(self.fake.requests, [])

    def test_push_sends_bearer_key(self):
        self.write_changes(synthetic_changes(100, 1100))
        code, out, err = self.run_load()
        self.assertEqual(code, 0, err)
        self.assertEqual(len(self.fake.requests), 3)
        for path, auth in self.fake.requests:
            self.assertEqual(path, "/api/v1/sync/push")              # 로그인 같은 다른 요청은 없다
            self.assertEqual(auth, "Bearer " + KEY)                  # 모든 배치에 같은 키

    def test_key_is_asked_once_with_the_server_key_prompt_and_stripped(self):
        self.write_changes(synthetic_changes(1, 1))
        prompts = []

        def getpass_fn(prompt=""):
            prompts.append(prompt)
            return "  \t" + KEY + " \r\n"

        code, out, err = self.run_load(getpass_fn=getpass_fn)
        self.assertEqual(code, 0, err)
        self.assertEqual(prompts, ["서버 키: "])
        self.assertEqual(self.fake.requests, [("/api/v1/sync/push", "Bearer " + KEY)])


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

    def test_wrong_key_401(self):
        self.write_changes(synthetic_changes(1, 3))
        code, out, err = self.run_load(getpass_fn=lambda prompt="": "wrong-key-xyz")
        self.assertEqual(code, load.EXIT_AUTH)
        self.assertIn("401", err)
        self.assertIn("서버가 키를 거절했다", err)
        self.assertNotIn("로그인", err)
        self.assertNotIn("wrong-key-xyz", out + err)
        self.assertNotIn(KEY, out + err)

    def test_401_is_not_retried(self):
        self.write_changes(synthetic_changes(100, 1100))               # 배치 3개
        with self.subTest("첫 배치부터 401"):
            code, out, err = self.run_load(getpass_fn=lambda prompt="": "wrong-key-xyz")
            self.assertEqual(code, load.EXIT_AUTH)
            self.assertEqual(self.fake.push_attempts, 1)               # 다시 보내지도, 뒤 배치로 가지도 않는다
            self.assertEqual(len(self.fake.requests), 1)
            self.assertEqual(self.fake.push_sizes, [])
        with self.subTest("둘째 배치에서 401"):
            self.fake.push_attempts = 0
            self.fake.requests.clear()
            self.fake.push_sizes.clear()
            self.fake.push_overrides[2] = (401, None, None)            # 서버가 도중에 키를 바꾼 것처럼
            code, out, err = self.run_load()
            self.assertEqual(code, load.EXIT_AUTH)
            self.assertEqual(self.fake.push_attempts, 2)               # 둘째 배치를 한 번만 보내고 멈춘다
            self.assertEqual(self.fake.push_sizes, [500, 500])         # 첫 배치와 둘째 배치가 한 번씩, 셋째는 없다
            self.assertIn("2/3", err)                                  # 어느 배치에서 멈췄는지는 알려 준다
            self.assertNotIn("다시 로그인", err)

    def test_network_error(self):
        self.write_changes(synthetic_changes(1, 3))
        code, out, err = self.run_load(server="http://127.0.0.1:%d" % free_port())
        self.assertEqual(code, load.EXIT_NETWORK)
        self.assertIn("연결", err)
        self.assertNotIn(KEY, out + err)

    def test_server_error_500(self):
        self.write_changes(synthetic_changes(1, 3))
        self.fake.push_overrides[1] = (500, {"error": "boom"}, None)
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_RESPONSE)
        self.assertIn("500", err)

    def test_redirect_is_not_followed(self):
        self.write_changes(synthetic_changes(1, 3))
        elsewhere = FakeServer()                                       # 키가 넘어가면 여기에 요청이 찍힌다
        self.addCleanup(elsewhere.close)
        self.fake.push_overrides[1] = (302, None, {"Location": elsewhere.url + "/api/v1/sync/push"})
        code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_RESPONSE)
        self.assertIn("리다이렉트", err)
        self.assertEqual(self.fake.push_attempts, 1)
        self.assertEqual(elsewhere.requests, [])
        self.assertNotIn(KEY, out + err)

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
        code, out, err = self.run_load(getpass_fn=no_key)
        self.assertEqual(code, load.EXIT_INVALID)
        self.assertIn("title", err)
        self.assertEqual(self.fake.requests, [])

    def test_missing_changes_file(self):
        code, out, err = self.run_load(getpass_fn=no_key)
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertIn("changes.json", err)
        self.assertIn("transform.py", err)

    def test_malformed_changes_file(self):
        (self.out / "changes.json").write_text("{not json", "utf-8")
        code, out, err = self.run_load(getpass_fn=no_key)
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertIn("changes.json", err)

    def test_bad_server_url(self):
        self.write_changes(synthetic_changes(1, 1))
        for url in ("ftp://example.com", "not-a-url", "   "):
            code, out, err = self.run_load(server=url, getpass_fn=no_key)
            self.assertEqual(code, load.EXIT_INPUT, url)

    def test_empty_key_is_refused(self):
        self.write_changes(synthetic_changes(1, 1))
        for given in ("", "   ", "\r\n"):
            with self.subTest(repr(given)):
                code, out, err = self.run_load(getpass_fn=lambda prompt="", given=given: given)
                self.assertEqual(code, load.EXIT_INPUT)
                self.assertIn("서버 키가 비어 있다", err)
                self.assertEqual(self.fake.requests, [])

    def test_key_that_cannot_be_a_header_value_is_refused_without_echoing_it(self):
        self.write_changes(synthetic_changes(1, 1))
        for given in ("two words", "line1\nline2", "키-한글", "tab\tinside"):
            with self.subTest(repr(given)):
                code, out, err = self.run_load(getpass_fn=lambda prompt="", given=given: given)
                self.assertEqual(code, load.EXIT_INPUT)
                self.assertIn("서버 키", err)
                self.assertNotIn(given, out + err)
                self.assertEqual(self.fake.requests, [])


class ArgumentTest(LoadTestBase):
    def run_main(self, argv):
        """(종료 코드, 출력 전부). 주입한 스트림 말고 진짜 stdout/stderr로 새는 것이 있으면 실패시키려고 그쪽도 붙잡는다."""
        leaked = io.StringIO()
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stderr(leaked), contextlib.redirect_stdout(leaked):
            code = load.main(argv, stdout=out, stderr=err, getpass_fn=no_key, input_fn=no_input, isatty_fn=at_terminal)
        self.assertEqual(leaked.getvalue(), "")
        return code, out.getvalue() + err.getvalue()

    def base_argv(self):
        return ["--server", self.fake.url, "--out", str(self.out)]

    def test_username_argument_is_gone(self):
        self.write_changes(synthetic_changes(1, 1))
        code, text = self.run_main(self.base_argv() + ["--username", "someone"])
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertEqual(load.EXIT_INPUT, 2)
        self.assertNotIn("someone", text)                            # 모르는 인자의 값은 출력하지 않는다
        self.assertEqual(self.fake.requests, [])

        captured = io.StringIO()
        with contextlib.redirect_stdout(captured), self.assertRaises(SystemExit) as raised:
            load.main(["--help"], stdout=io.StringIO(), stderr=io.StringIO(), getpass_fn=no_key, input_fn=no_input)
        self.assertEqual(raised.exception.code, 0)
        self.assertNotIn("--username", captured.getvalue())
        self.assertNotIn("비밀번호", captured.getvalue())
        self.assertFalse(hasattr(load.Session, "login"))

    def test_key_cannot_be_passed_as_an_argument(self):
        self.write_changes(synthetic_changes(1, 1))
        cases = [([flag, KEY], 2) for flag in ("--key", "--password", "--token")]
        cases += [([flag + "=" + KEY], 1) for flag in ("--key", "--password", "--token")]
        cases += [([KEY], 1), (["a key with spaces " + KEY], 1)]       # 위치 인자로도, 공백이 든 값으로도
        for index, (extra, count) in enumerate(cases):
            with self.subTest(case=index):
                code, text = self.run_main(self.base_argv() + extra)
                self.assertEqual(code, load.EXIT_INPUT)
                self.assertNotIn(KEY, text)                          # stderr·stdout 어디에도 키가 없다
                self.assertIn("알 수 없는 인자가 %d개" % count, text)
                self.assertIn("값은 출력하지 않는다", text)
                self.assertIn("usage:", text)                        # 사용법은 보인다
                self.assertEqual(self.fake.requests, [])

    def test_other_argparse_errors_never_echo_given_values(self):
        self.write_changes(synthetic_changes(1, 1))
        # 줄여 쓴 플래그는 받아 주지 않으므로 모르는 인자로 센다(값은 어느 쪽이든 출력하지 않는다).
        for name, extra, message in (
            ("값이 붙은 플래그", ["--dry-run=" + KEY], "인자가 올바르지 않다"),
            ("줄여 쓴 플래그에 값을 붙임", ["--dry=" + KEY], "알 수 없는 인자가 1개"),
        ):
            with self.subTest(name):
                code, text = self.run_main(["--server", self.fake.url] + extra)
                self.assertEqual(code, load.EXIT_INPUT)
                self.assertNotIn(KEY, text)
                self.assertIn(message, text)
                self.assertIn("usage:", text)
                self.assertEqual(self.fake.requests, [])

    def test_abbreviated_options_are_not_accepted_so_a_value_never_becomes_the_server_address(self):
        self.write_changes(synthetic_changes(1, 1))
        cases = [
            ["--s=" + KEY, "--out", str(self.out)],                   # --server로 줄여 쓰고 값을 붙임
            ["--serv", KEY, "--out", str(self.out)],                  # --server로 줄여 쓰고 값을 따로 줌
        ]
        cases += [self.base_argv() + extra for extra in (["--s=" + KEY], ["--serv", KEY])]   # 정식 --server도 함께
        for index, argv in enumerate(cases):
            with self.subTest(case=index):
                code, text = self.run_main(argv)
                self.assertEqual(code, load.EXIT_INPUT)
                self.assertEqual(load.EXIT_INPUT, 2)
                self.assertNotIn(KEY, text)                          # 서버 주소로 읽혀 경고 문구에 찍히지 않는다
                self.assertIn("usage:", text)
                self.assertEqual(self.fake.requests, [])

    def test_missing_required_argument_names_the_option_but_not_other_values(self):
        code, text = self.run_main(["--out", str(self.out)])
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertIn("required: --server", text)                    # 고정 문구로 바뀌지 않고 어느 옵션이 빠졌는지 알려 준다
        self.assertNotIn("인자가 올바르지 않다", text)
        self.assertIn("usage:", text)
        self.assertNotIn(str(self.out), text)

        code, text = self.run_main(["--server"])
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertIn("argument --server: expected one argument", text)
        self.assertNotIn("인자가 올바르지 않다", text)
        self.assertIn("usage:", text)


class TerminalTest(LoadTestBase):
    """tty가 아니면 getpass가 입력을 화면에 그대로 보이는 대체 동작으로 넘어가므로, 키를 읽기 전에 끝낸다."""

    def test_key_is_not_read_when_stdin_is_not_a_terminal(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(getpass_fn=no_key, isatty_fn=not_at_terminal)
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertIn("터미널", err)
        self.assertIn("아무것도 보내지 않았다", err)
        self.assertEqual(self.fake.requests, [])
        self.assertEqual(self.fake.push_attempts, 0)

    def test_check_comes_before_the_plain_http_confirmation(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(server="http://example.invalid", getpass_fn=no_key, input_fn=no_input,
                                       isatty_fn=not_at_terminal)       # 확인도 키도 묻지 않는다(둘 다 표준 입력을 읽는다)
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertIn("터미널", err)

    def test_dry_run_and_empty_changes_do_not_need_a_terminal(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(getpass_fn=no_key, extra=["--dry-run"], isatty_fn=not_at_terminal)
        self.assertEqual(code, 0, err)
        self.write_changes(synthetic_changes(0, 0))
        code, out, err = self.run_load(getpass_fn=no_key, isatty_fn=not_at_terminal)
        self.assertEqual(code, 0, err)
        self.assertEqual(self.fake.requests, [])

    def test_a_terminal_reads_the_key_as_before(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(isatty_fn=at_terminal)
        self.assertEqual(code, 0, err)
        self.assertEqual(len(self.fake.store), 2)

    def test_default_check_looks_at_the_real_stdin(self):
        self.write_changes(synthetic_changes(1, 1))
        out, err = io.StringIO(), io.StringIO()
        with mock.patch.object(sys, "stdin", io.StringIO(KEY + "\n")):       # 파이프로 키를 흘려 넣은 상황
            code = load.main(["--server", self.fake.url, "--out", str(self.out)], stdout=out, stderr=err,
                             getpass_fn=no_key, input_fn=no_input)
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertNotIn(KEY, out.getvalue() + err.getvalue())
        self.assertEqual(self.fake.requests, [])

    def test_stdin_is_tty(self):
        class Terminal:
            def isatty(self):
                return True

        closed = io.StringIO()
        closed.close()
        for name, stdin, expected in (("StringIO", io.StringIO(), False), ("터미널", Terminal(), True),
                                      ("없음", None, False), ("닫힘", closed, False)):
            with self.subTest(name), mock.patch.object(sys, "stdin", stdin):
                self.assertEqual(load.stdin_is_tty(), expected)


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
    def test_server_with_a_path_is_refused_before_the_key(self):
        self.write_changes(synthetic_changes(1, 1))
        for suffix in ("/api", "/api/v1/sync/push", "/todo/", "//", "?x=1", "#frag", "/;a=b"):
            with self.subTest(suffix):
                code, out, err = self.run_load(server=self.fake.url + suffix, getpass_fn=no_key, input_fn=no_input)
                self.assertEqual(code, load.EXIT_INPUT)
                self.assertIn("경로", err)
                self.assertIn("/api/v1", err)                             # 왜 안 되는지(뒤에 그대로 이어 붙인다)를 말해 준다
                self.assertEqual(self.fake.requests, [])

    def test_dry_run_refuses_a_path_too(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(server=self.fake.url + "/api", extra=["--dry-run"], getpass_fn=no_key)
        self.assertEqual(code, load.EXIT_INPUT)
        self.assertNotIn("--dry-run: 아무것도", out)

    def test_plain_http_confirmation_is_not_asked_for_a_refused_address(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(server="http://example.invalid/api", getpass_fn=no_key, input_fn=no_input)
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
    def test_plain_http_remote_asks_before_the_key(self):
        self.write_changes(synthetic_changes(1, 1))
        calls = []

        def answer_no(prompt=""):
            calls.append("input")
            return "n"

        code, out, err = self.run_load(server="http://example.invalid", getpass_fn=no_key, input_fn=answer_no)
        self.assertEqual(code, load.EXIT_DECLINED)
        self.assertEqual(calls, ["input"])
        self.assertIn("https", out + err)

    def test_plain_http_remote_non_interactive_is_declined(self):
        self.write_changes(synthetic_changes(1, 1))

        def eof(prompt=""):
            raise EOFError

        code, out, err = self.run_load(server="http://example.invalid", getpass_fn=no_key, input_fn=eof)
        self.assertEqual(code, load.EXIT_DECLINED)

    def test_plain_http_remote_proceeds_after_yes(self):
        self.write_changes(synthetic_changes(1, 1))
        calls = []

        def answer_yes(prompt=""):
            calls.append("input")
            return "yes"

        def key(prompt=""):
            calls.append("getpass")
            return KEY

        with mock.patch.object(load, "is_insecure_remote", return_value=True):
            code, out, err = self.run_load(getpass_fn=key, input_fn=answer_yes)
        self.assertEqual(code, 0, err)
        self.assertEqual(calls, ["input", "getpass"])              # 확인이 먼저, 키는 그 다음
        self.assertEqual(len(self.fake.store), 2)

    def test_loopback_and_https_never_ask(self):
        self.write_changes(synthetic_changes(1, 1))
        code, out, err = self.run_load(input_fn=no_input)          # 127.0.0.1은 http여도 묻지 않는다
        self.assertEqual(code, 0, err)


class SecretTest(LoadTestBase):
    def test_key_never_appears_in_output(self):
        scenarios = []
        changes = synthetic_changes(100, 1100)

        def scenario(name, prepare=None, **kw):
            self.fake.store.clear()
            self.fake.push_overrides.clear()
            self.fake.mangle_response = None
            self.fake.drop_result = False
            self.fake.push_attempts = 0
            if prepare:
                prepare()
            self.write_changes(changes)
            code, out, err = self.run_load(**kw)
            scenarios.append((name, code, out + err))

        def override(status, body):
            return lambda: self.fake.push_overrides.update({1: (status, body, None)})

        def echo_in_success(body):
            body["note"] = KEY                                       # 성공 응답에 키가 섞여 있어도 출력하지 않는다

        scenario("성공")
        scenario("성공 응답에 키가 섞임", lambda: setattr(self.fake, "mangle_response", echo_in_success))
        scenario("서버가 키를 되돌려 보내는 400", override(400, {"error": "echo " + KEY}))
        scenario("401 본문에 키가 섞임", override(401, {"error": "bad key " + KEY}))
        wrong = "wrong-" + KEY[6:]
        scenario("틀린 키로 401", getpass_fn=lambda prompt="": wrong)
        scenario("JSON 오류 본문에 키가 섞인 500", override(500, {"error": "boom " + KEY}))
        scenario("JSON이 아닌 오류 본문에 키가 섞인 500", override(500, ("oops " + KEY).encode()))
        scenario("error 필드가 없는 JSON 본문에 키가 섞인 503", override(503, {"detail": KEY}))
        scenario("네트워크 오류", server="http://127.0.0.1:%d" % free_port())

        for name, code, text in scenarios:
            self.assertNotIn(KEY, text, name)
            self.assertNotIn("Bearer", text, name)
        by_name = {name: (code, text) for name, code, text in scenarios}
        self.assertEqual(by_name["성공"][0], 0)
        self.assertEqual(by_name["성공 응답에 키가 섞임"][0], 0)
        self.assertEqual(by_name["401 본문에 키가 섞임"][0], load.EXIT_AUTH)
        self.assertEqual(by_name["틀린 키로 401"][0], load.EXIT_AUTH)
        self.assertNotIn(wrong, by_name["틀린 키로 401"][1])             # 실제로 입력한 키도 출력에 없다
        for name in ("서버가 키를 되돌려 보내는 400", "JSON 오류 본문에 키가 섞인 500",
                     "JSON이 아닌 오류 본문에 키가 섞인 500", "error 필드가 없는 JSON 본문에 키가 섞인 503"):
            self.assertIn("***", by_name[name][1], name)             # 지워서 보여 준다
        self.assertEqual(sorted(p.name for p in self.out.iterdir()), ["changes.json"])  # load는 아무것도 쓰지 않는다
        for path in self.tmp.rglob("*"):
            if path.is_file():
                self.assertNotIn(KEY.encode(), path.read_bytes(), str(path))

    def test_redact_also_covers_the_json_escaped_form(self):
        key = 'ab"c\\d'
        session = load.Session("http://127.0.0.1:1", key)
        escaped = json.dumps(key)[1:-1]
        self.assertNotEqual(escaped, key)
        text = session.redact("raw %s and escaped %s" % (key, escaped))
        self.assertEqual(text, "raw *** and escaped ***")

    def test_unexpected_exception_prints_only_its_type(self):
        self.write_changes(synthetic_changes(1, 1))
        with mock.patch.object(load, "push_all", side_effect=RuntimeError("boom " + KEY)):
            code, out, err = self.run_load()
        self.assertEqual(code, load.EXIT_INTERNAL)
        self.assertIn("RuntimeError", err)
        self.assertNotIn(KEY, out + err)
        self.assertNotIn("boom", out + err)


if __name__ == "__main__":
    unittest.main()
