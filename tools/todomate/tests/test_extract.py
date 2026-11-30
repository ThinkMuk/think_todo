"""extract.py 테스트. 가짜 전송이 runQuery 요청의 limit·startAt을 실제로 해석해 답한다.
실제 todo mate·Firestore에는 요청하지 않는다(실제 전송·클립보드·터미널 입력 함수는 setUp에서 호출되면 실패하도록 막는다).
토큰은 모두 테스트가 만든 가짜 값이다."""
import argparse
import base64
import collections
import datetime
import http.server
import io
import json
import os
import random
import select
import shutil
import socket
import sys
import tempfile
import termios
import threading
import time
import traceback
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
TOOL_DIR = HERE.parent
FIXTURES = HERE / "fixtures"
sys.path.insert(0, str(TOOL_DIR))

import extract  # noqa: E402
import transform  # noqa: E402

# setUp이 모듈의 함수를 막기 전에 진짜 함수를 잡아 둔다(진짜 함수를 직접 시험하는 테스트용)
REAL_TRANSPORT = extract.urllib_transport
REAL_CLEAR_CLIPBOARD = extract.clear_clipboard
REAL_READ_SECRET = extract.read_secret

NOW = 1_800_000_000.0
UID = "uid-test-0001"
OTHER_UID = "uid-someone-else"
URL = "https://firestore.googleapis.com/v1/projects/mate-914f3/databases/(default)/documents:runQuery"
READ_TIME = "2027-01-15T08:00:00.000000Z"

Result = collections.namedtuple("Result", "code out err clock")


# ---------------------------------------------------------------- 가짜 재료

def b64(obj):
    return base64.urlsafe_b64encode(json.dumps(obj).encode("utf-8")).rstrip(b"=").decode("ascii")


def make_token(ttl=3600, uid=UID, aud=extract.PROJECT_ID, iss=extract.ISSUER, tag="Zq", omit=()):
    payload = {"aud": aud, "iss": iss, "sub": uid, "exp": int(NOW + ttl), "iat": int(NOW)}
    for key in omit:
        payload.pop(key, None)
    return b64({"alg": "RS256", "typ": "JWT"}) + "." + b64(payload) + "." + "SIG-" + tag * 80


def doc_name(collection, ident):
    return "projects/mate-914f3/databases/(default)/documents/%s/%s" % (collection, ident)


def make_doc(collection, n, uid=UID):
    field = "userID" if collection == "Goal" else "writerID"
    ident = "%s%05d" % (collection[0].lower(), n)
    fields = {
        field: {"stringValue": uid},
        "id": {"stringValue": ident},
        "content": {"stringValue": "할 일 %d \U0001F600" % n},
        "date": {"integerValue": str(1764547200000 + n * 86400000)},
        "isDone": {"booleanValue": n % 2 == 0},
        "memo": {"nullValue": None},
        "ratio": {"doubleValue": 0.5},
        "tags": {"arrayValue": {"values": [{"stringValue": "건강"}, {"integerValue": "7"}]}},
        "extra": {"mapValue": {"fields": {"at": {"timestampValue": "2025-12-01T00:00:00.5Z"}}}},
    }
    return {"name": doc_name(collection, ident), "fields": fields,
            "createTime": "2025-11-01T00:00:00.123456Z", "updateTime": "2025-11-02T00:00:00.654321Z"}


def make_data(goals, todos, other_goals=3, other_todos=20):
    """내 문서와 남의 문서를 섞어 둔다(필터가 안 걸리면 건수가 틀어진다)."""
    return {
        "Goal": [make_doc("Goal", i) for i in range(1, goals + 1)]
                + [make_doc("Goal", 50000 + i, OTHER_UID) for i in range(other_goals)],
        "TodoItem": [make_doc("TodoItem", i) for i in range(1, todos + 1)]
                    + [make_doc("TodoItem", 50000 + i, OTHER_UID) for i in range(other_todos)],
    }


def own_sorted(data, collection, uid=UID):
    field = "userID" if collection == "Goal" else "writerID"
    return sorted((d for d in data[collection] if d["fields"][field]["stringValue"] == uid), key=lambda d: d["name"])


class FakeClock:
    def __init__(self, now=NOW):
        self.now = now
        self.sleeps = []

    def __call__(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds


class MidRng:
    """지터의 가운데 값(배수 1.0)을 돌려줘서 지연을 결정적으로 만든다."""

    def uniform(self, a, b):
        return (a + b) / 2


class FakeFirestore:
    """runQuery를 흉내 낸다. 요청의 where(소유자)·orderBy(__name__ ASC)·startAt·limit을 해석해 답하고 모든 요청을 기록한다.
    hook(index, body)이 None이 아니면 그 값을 쓴다: (상태, 바이트)를 돌려주거나, 예외 객체를 돌려주면 던진다."""

    def __init__(self, data, hook=None, add_done=False):
        self.data = data
        self.hook = hook
        self.add_done = add_done
        self.calls = []

    def __call__(self, url, payload, headers):
        index = len(self.calls)
        body = json.loads(payload.decode("utf-8"))
        self.calls.append({"url": url, "body": body, "headers": dict(headers), "query": body["structuredQuery"]})
        if self.hook:
            forced = self.hook(index, body)
            if isinstance(forced, BaseException):
                raise forced
            if forced is not None:
                return forced
        return 200, json.dumps(self.answer(body)).encode("utf-8")

    def answer(self, body):
        query = body["structuredQuery"]
        collection = query["from"][0]["collectionId"]
        flt = query["where"]["fieldFilter"]
        field, uid = flt["field"]["fieldPath"], flt["value"]["stringValue"]
        assert flt["op"] == "EQUAL"
        assert query["orderBy"] == [{"field": {"fieldPath": "__name__"}, "direction": "ASCENDING"}]
        docs = sorted((d for d in self.data[collection] if d["fields"].get(field, {}).get("stringValue") == uid),
                      key=lambda d: d["name"])
        start = query.get("startAt")
        if start:
            cursor = start["values"][0]["referenceValue"]
            docs = [d for d in docs if (d["name"] >= cursor if start["before"] else d["name"] > cursor)]
        docs = docs[:query["limit"]]
        elements = [{"document": d, "readTime": READ_TIME} for d in docs] or [{"readTime": READ_TIME}]
        if self.add_done:
            elements.append({"readTime": READ_TIME, "done": True})
        return elements


def error_body(message, code=500, status="INTERNAL"):
    return json.dumps({"error": {"code": code, "message": message, "status": status}}).encode("utf-8")


def tree_bytes(directory):
    """폴더 아래 모든 파일의 내용을 이어 붙인다."""
    chunks = []
    for path in sorted(Path(directory).rglob("*")):
        if path.is_file():
            chunks.append(path.read_bytes())
    return b"\n".join(chunks)


# ---------------------------------------------------------------- 공통 바탕

class ExtractTestCase(unittest.TestCase):
    def setUp(self):
        self.leaks = []
        for name in ("urllib_transport", "clear_clipboard", "read_secret"):
            patcher = mock.patch.object(extract, name, side_effect=self.leak_recorder(name))
            patcher.start()
            self.addCleanup(patcher.stop)
        self.tmp = Path(tempfile.mkdtemp(prefix="extract-test-"))
        self.addCleanup(shutil.rmtree, str(self.tmp), True)
        self.raw = self.tmp / "raw"
        self.addCleanup(self.assert_no_leaks)

    def leak_recorder(self, name):
        def record(*args, **kwargs):
            self.leaks.append(name)
            raise AssertionError("테스트가 실제 %s를 호출했다" % name)
        return record

    def assert_no_leaks(self):
        self.assertEqual(self.leaks, [], "테스트가 실제 전송·클립보드·터미널 입력을 건드렸다")

    def run_main(self, token, transport, clock=None, args=(), read_token=None, clear=None, raw=None):
        clock = clock or FakeClock()
        out, err = io.StringIO(), io.StringIO()
        code = extract.main(
            ["--raw", str(raw or self.raw)] + list(args), stdout=out, stderr=err,
            transport=transport, clock=clock, sleep=clock.sleep, rng=MidRng(),
            read_token=read_token or (lambda prompt: token), clear_clipboard_fn=clear or (lambda: False))
        return Result(code, out.getvalue(), err.getvalue(), clock)

    def run_direct(self, token, transport, raw):
        """main을 거치지 않고 run을 불러 ExtractError를 그대로 돌려받는다."""
        clock = FakeClock()
        env = extract.Env(io.StringIO(), io.StringIO(), transport=transport, clock=clock, sleep=clock.sleep,
                          rng=MidRng(), read_token=lambda prompt: token, clear_clipboard_fn=lambda: False)
        try:
            extract.run(argparse.Namespace(raw=str(raw), force=False), env)
        except extract.ExtractError as e:
            return e
        return None

    def load(self, name):
        return json.loads((self.raw / name).read_text("utf-8"))

    def assert_raw_empty(self):
        self.assertEqual(sorted(p.name for p in self.raw.glob("*")) if self.raw.exists() else [], [])


# ---------------------------------------------------------------- 페이지 나누기

class PaginationTests(ExtractTestCase):
    def test_pagination_collects_all_pages(self):
        data = make_data(goals=5, todos=612)
        fake = FakeFirestore(data)
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, 0, r.err)

        # 탐침 1 + Goal 1쪽 + TodoItem 3쪽(300·300·12)
        self.assertEqual(len(fake.calls), 5)
        probe, goal, todo1, todo2, todo3 = [c["query"] for c in fake.calls]
        self.assertEqual(probe["limit"], 1)
        self.assertEqual(probe["from"], [{"collectionId": "Goal"}])
        self.assertEqual(probe["where"]["fieldFilter"]["field"]["fieldPath"], "userID")
        self.assertEqual(probe["where"]["fieldFilter"]["value"], {"stringValue": UID})
        self.assertNotIn("startAt", probe)
        for query in (goal, todo1, todo2, todo3):
            self.assertEqual(query["limit"], 300)
        self.assertEqual(goal["from"], [{"collectionId": "Goal"}])
        self.assertNotIn("startAt", goal)
        self.assertNotIn("startAt", todo1)

        own = own_sorted(data, "TodoItem")
        self.assertEqual(len(own), 612)
        self.assertEqual(todo2["startAt"], {"values": [{"referenceValue": own[299]["name"]}], "before": False})
        self.assertEqual(todo3["startAt"], {"values": [{"referenceValue": own[599]["name"]}], "before": False})
        self.assertIs(todo2["startAt"]["before"], False)
        for query in (todo1, todo2, todo3):
            self.assertEqual(query["from"], [{"collectionId": "TodoItem"}])
            self.assertEqual(query["where"]["fieldFilter"]["field"]["fieldPath"], "writerID")

        self.assertEqual(self.load("TodoItem.json"), own)            # 남의 문서가 섞이지 않고 순서·건수가 맞다
        self.assertEqual(self.load("Goal.json"), own_sorted(data, "Goal"))
        self.assertEqual(self.load("manifest.json")["collections"], {"Goal": 5, "TodoItem": 612})

    def test_exact_limit_page_requests_one_more_empty_page(self):
        data = make_data(goals=300, todos=0)
        fake = FakeFirestore(data)
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, 0, r.err)
        # 탐침, Goal 300건(꽉 참) → 빈 쪽 한 번 더, TodoItem 빈 쪽
        self.assertEqual(len(fake.calls), 4)
        goals = own_sorted(data, "Goal")
        self.assertEqual(fake.calls[2]["query"]["startAt"],
                         {"values": [{"referenceValue": goals[-1]["name"]}], "before": False})
        self.assertEqual(self.load("Goal.json"), goals)
        self.assertEqual(self.load("TodoItem.json"), [])
        self.assertEqual(self.load("manifest.json")["collections"], {"Goal": 300, "TodoItem": 0})

    def test_done_and_readtime_only_elements_are_ignored(self):
        data = make_data(goals=2, todos=12)
        r = self.run_main(make_token(), FakeFirestore(data, add_done=True))
        self.assertEqual(r.code, 0, r.err)
        self.assertEqual(self.load("manifest.json")["collections"], {"Goal": 2, "TodoItem": 12})

    def test_requests_use_only_two_headers_and_no_api_key(self):
        token = make_token()
        fake = FakeFirestore(make_data(goals=2, todos=3))
        self.assertEqual(self.run_main(token, fake).code, 0)
        self.assertGreaterEqual(len(fake.calls), 3)
        for call in fake.calls:
            self.assertEqual(call["url"], URL)
            self.assertNotIn("key=", call["url"])
            self.assertEqual(set(call["headers"]), {"Authorization", "Content-Type"})
            self.assertEqual(call["headers"]["Authorization"], "Bearer " + token)
            self.assertEqual(call["headers"]["Content-Type"], "application/json")
            self.assertEqual(call["query"]["orderBy"], [{"field": {"fieldPath": "__name__"}, "direction": "ASCENDING"}])

    def test_duplicate_name_stops_the_run(self):
        data = make_data(goals=1, todos=312)
        own = own_sorted(data, "TodoItem")

        def hook(index, body):          # TodoItem 2쪽에 1쪽에서 받은 문서를 다시 끼워 넣는다
            if index == 3:
                return 200, json.dumps([{"document": own[10], "readTime": READ_TIME}]).encode("utf-8")
        r = self.run_main(make_token(), FakeFirestore(data, hook))
        self.assertEqual(r.code, extract.EXIT_REMOTE)
        self.assertIn("name", r.err)
        self.assertIn("또 왔다", r.err)
        self.assert_raw_empty()


# ---------------------------------------------------------------- 토큰 검사

class TokenTests(ExtractTestCase):
    def assert_refused_before_any_request(self, token, code, fragment):
        fake = FakeFirestore(make_data(1, 1))
        r = self.run_main(token, fake)
        self.assertEqual(r.code, code, r.err)
        self.assertIn(fragment, r.err)
        self.assertEqual(fake.calls, [])
        self.assert_raw_empty()

    def test_aud_mismatch_rejected(self):
        self.assert_refused_before_any_request(make_token(aud="other-project"), extract.EXIT_INPUT, "aud")

    def test_iss_mismatch_rejected(self):
        self.assert_refused_before_any_request(make_token(iss="https://securetoken.google.com/other"), extract.EXIT_INPUT, "iss")

    def test_missing_sub_and_exp_rejected(self):
        self.assert_refused_before_any_request(make_token(omit=("sub",)), extract.EXIT_INPUT, "sub")
        self.assert_refused_before_any_request(make_token(omit=("exp",)), extract.EXIT_INPUT, "exp")

    def test_lifetime_under_600_seconds_rejected(self):
        self.assert_refused_before_any_request(make_token(ttl=599), extract.EXIT_TOKEN, "새로 받고 다시 실행")
        self.assert_refused_before_any_request(make_token(ttl=-30), extract.EXIT_TOKEN, "새로 받고 다시 실행")

    def test_lifetime_boundary_is_600_seconds(self):
        payload = json.loads(base64.urlsafe_b64decode(make_token(ttl=600).split(".")[1] + "=="))
        self.assertEqual(extract.check_claims(payload, NOW)[0], UID)
        with self.assertRaises(extract.ExtractError):
            extract.check_claims(payload, NOW + 1)

    def test_not_a_jwt_rejected_without_echoing_input(self):
        secret = "hunter2-not-a-jwt"
        self.assert_refused_before_any_request(secret, extract.EXIT_INPUT, "JWT 형식이 아니다")
        r = self.run_main(secret, FakeFirestore(make_data(1, 1)))
        self.assertNotIn(secret, r.err + r.out)

    def test_payload_that_is_not_json_rejected_without_underlying_message(self):
        token = "eyJhbGciOiJSUzI1NiJ9.bm90LWpzb24.SIG-abc"          # payload = "not-json"
        r = self.run_main(token, FakeFirestore(make_data(1, 1)))
        self.assertEqual(r.code, extract.EXIT_INPUT)
        self.assertIn("payload", r.err)

    def test_normalize_strips_bracketed_paste_markers_and_whitespace(self):
        token = make_token()
        self.assertEqual(extract.normalize_token("\x1b[200~" + token + "\x1b[201~"), token)
        self.assertEqual(extract.normalize_token("  " + token + " \t"), token)
        for bad in ("", "a.b", "a.b.c.d", "a b.c.d", token + "\x07", "Bearer " + token):
            with self.assertRaises(extract.InputProblem, msg=repr(bad)):
                extract.normalize_token(bad)


# ---------------------------------------------------------------- 오류·재시도

class FailureTests(ExtractTestCase):
    def test_probe_403_prints_status_body_and_app_check_hint_then_stops(self):
        body = error_body("Missing or insufficient permissions.", 403, "PERMISSION_DENIED")
        fake = FakeFirestore(make_data(1, 1), hook=lambda i, b: (403, body))
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, extract.EXIT_REMOTE)
        self.assertIn("403", r.err)
        self.assertIn("Missing or insufficient permissions.", r.err)
        self.assertIn("App Check 강제 또는 보안 규칙 거부일 수 있다. 이 스크립트로는 더 진행할 수 없으니 그대로 알려 달라", r.err)
        self.assertEqual(len(fake.calls), 1)                   # 탐침 한 번이 전부
        self.assertEqual(r.clock.sleeps, [])
        self.assert_raw_empty()

    def test_probe_error_element_inside_http_200_stops(self):
        body = json.dumps([{"error": {"code": 403, "message": "denied-by-rules", "status": "PERMISSION_DENIED"}}]).encode()
        fake = FakeFirestore(make_data(1, 1), hook=lambda i, b: (200, body))
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, extract.EXIT_REMOTE)
        self.assertIn("error", r.err)
        self.assertIn("denied-by-rules", r.err)
        self.assertEqual(len(fake.calls), 1)
        self.assert_raw_empty()

    def test_error_element_mid_stream_inside_http_200_is_detected(self):
        data = make_data(goals=1, todos=312)
        own = own_sorted(data, "TodoItem")

        def hook(index, body):          # TodoItem 2쪽: HTTP 200인데 문서 뒤에 error 원소가 붙어 있다
            if index == 3:
                elements = [{"document": own[300], "readTime": READ_TIME},
                            {"error": {"code": 500, "message": "stream-broke-midway", "status": "INTERNAL"}}]
                return 200, json.dumps(elements).encode("utf-8")
        fake = FakeFirestore(data, hook)
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, extract.EXIT_REMOTE)
        self.assertIn("stream-broke-midway", r.err)
        self.assertIn("2번째 원소", r.err)
        self.assertEqual(len(fake.calls), 4)                    # 다시 시도하지 않는다
        self.assertEqual(r.clock.sleeps, [])
        self.assert_raw_empty()                                  # manifest도 최종 파일도 임시 파일도 없다

    def test_429_then_network_error_then_success_retries_with_backoff(self):
        def hook(index, body):
            if index == 0:
                return 429, error_body("slow down", 429, "RESOURCE_EXHAUSTED")
            if index == 1:
                return extract.NetworkError("URLError")
        fake = FakeFirestore(make_data(2, 3), hook)
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, 0, r.err)
        self.assertEqual(r.clock.sleeps, [1.0, 1.5])
        self.assertEqual(len(fake.calls), 2 + 3)                 # 재시도 2번 + 탐침 + Goal + TodoItem
        self.assertEqual(self.load("manifest.json")["collections"], {"Goal": 2, "TodoItem": 3})

    def test_every_retryable_status_is_retried_once_then_succeeds(self):
        self.assertEqual(set(extract.RETRY_STATUSES), {429, 500, 502, 503, 504})
        for status in sorted(extract.RETRY_STATUSES):
            with self.subTest(status=status):
                fake = FakeFirestore(make_data(1, 1), hook=lambda i, b, s=status: (s, error_body("retry me", s, "X")) if i == 0 else None)
                r = self.run_main(make_token(), fake, raw=self.tmp / ("raw-%d" % status))
                self.assertEqual(r.code, 0, r.err)
                self.assertEqual(r.clock.sleeps, [1.0])
                self.assertEqual(len(fake.calls), 4)            # 실패 1 + 탐침 + Goal + TodoItem

    def test_retries_exhausted_stops_after_six_retries(self):
        fake = FakeFirestore(make_data(1, 1), hook=lambda i, b: (503, error_body("unavailable", 503, "UNAVAILABLE")))
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, extract.EXIT_REMOTE)
        self.assertEqual(len(fake.calls), 7)                     # 첫 시도 + 재시도 6회
        self.assertEqual(len(r.clock.sleeps), 6)
        expected = [1.0 * 1.5 ** i for i in range(6)]
        for got, want in zip(r.clock.sleeps, expected):
            self.assertAlmostEqual(got, want)
        self.assertIn("6회", r.err)
        self.assertIn("503", r.err)
        self.assert_raw_empty()

    def test_network_error_forever_is_retried_then_stops(self):
        fake = FakeFirestore(make_data(1, 1), hook=lambda i, b: extract.NetworkError("URLError"))
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, extract.EXIT_REMOTE)
        self.assertEqual(len(fake.calls), 7)
        self.assertIn("네트워크", r.err)

    def test_backoff_delay_is_capped_and_jittered(self):
        rng = random.Random(7)
        for retry in range(40):
            base = min(60.0, 1.5 ** retry)
            delay = extract.backoff_delay(retry, rng)
            self.assertLessEqual(delay, 60.0)
            self.assertGreaterEqual(delay, min(60.0, base * 0.5) - 1e-9)
        self.assertEqual(extract.backoff_delay(0, MidRng()), 1.0)
        self.assertEqual(extract.backoff_delay(30, MidRng()), 60.0)

    def test_400_401_403_404_are_not_retried(self):
        for status, code in ((400, extract.EXIT_REMOTE), (401, extract.EXIT_TOKEN),
                             (403, extract.EXIT_REMOTE), (404, extract.EXIT_REMOTE)):
            with self.subTest(status=status):
                fake = FakeFirestore(make_data(1, 1), hook=lambda i, b, s=status: (s, error_body("nope-%d" % s, s, "X")))
                r = self.run_main(make_token(), fake, raw=self.tmp / ("raw-%d" % status))
                self.assertEqual(r.code, code, r.err)
                self.assertEqual(len(fake.calls), 1)
                self.assertEqual(r.clock.sleeps, [])
                self.assertIn("HTTP %d" % status, r.err)
                self.assertIn("nope-%d" % status, r.err)

    def test_401_tells_to_get_a_new_token_and_rerun_from_scratch(self):
        fake = FakeFirestore(make_data(1, 1), hook=lambda i, b: (401, error_body("expired", 401, "UNAUTHENTICATED")))
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, extract.EXIT_TOKEN)
        self.assertIn("토큰이 만료됐거나 무효다", r.err)
        self.assertIn("새 토큰으로 처음부터 다시 실행하라", r.err)

    def test_http_200_with_non_json_or_non_array_body_stops(self):
        for body in (b"<html>oops</html>", json.dumps({"document": {}}).encode(), b"[1]"):
            with self.subTest(body=body):
                fake = FakeFirestore(make_data(1, 1), hook=lambda i, b, body=body: (200, body))
                r = self.run_main(make_token(), fake, raw=self.tmp / ("raw-%d" % len(body)))
                self.assertEqual(r.code, extract.EXIT_REMOTE)
                self.assertEqual(len(fake.calls), 1)


# ---------------------------------------------------------------- 수명

class LifetimeTests(ExtractTestCase):
    def data(self):
        return make_data(goals=3, todos=612)

    def test_stops_after_a_page_when_less_than_120_seconds_remain(self):
        clock = FakeClock()

        def hook(index, body):
            if index == 2:                      # TodoItem 1쪽(꽉 참)을 받는 사이에 시간이 흘러 100초만 남는다
                clock.now += 3500
        fake = FakeFirestore(self.data(), hook)
        r = self.run_main(make_token(ttl=3600), fake, clock=clock)
        self.assertEqual(r.code, extract.EXIT_TOKEN)
        self.assertIn("새 토큰으로 처음부터 다시 실행하라", r.err)
        self.assertEqual(len(fake.calls), 3)
        self.assert_raw_empty()

    def test_stops_between_collections_when_less_than_120_seconds_remain(self):
        clock = FakeClock()

        def hook(index, body):
            if index == 1:                      # Goal을 다 받은 직후 TodoItem이 남아 있다
                clock.now += 3500
        fake = FakeFirestore(self.data(), hook)
        r = self.run_main(make_token(ttl=3600), fake, clock=clock)
        self.assertEqual(r.code, extract.EXIT_TOKEN)
        self.assertEqual(len(fake.calls), 2)
        self.assert_raw_empty()

    def test_finishing_the_last_page_with_little_lifetime_keeps_the_dump(self):
        clock = FakeClock()

        def hook(index, body):
            if index == 4:                      # 마지막 쪽(12건)을 받는 사이에 100초만 남는다. 더 받을 것이 없으니 버리지 않는다
                clock.now += 3500
        fake = FakeFirestore(self.data(), hook)
        r = self.run_main(make_token(ttl=3600), fake, clock=clock)
        self.assertEqual(r.code, 0, r.err)
        self.assertEqual(self.load("manifest.json")["collections"], {"Goal": 3, "TodoItem": 612})


# ---------------------------------------------------------------- 저장

class StorageTests(ExtractTestCase):
    def test_raw_documents_saved_unmodified(self):
        data = make_data(goals=4, todos=9)
        data["TodoItem"][0]["fields"]["content"] = {"stringValue": "한글 \U0001F600 \"따옴표\" \\ 줄\n바꿈"}
        data["TodoItem"][1]["fields"]["big"] = {"integerValue": "9007199254740993"}      # 문자열 그대로여야 한다
        r = self.run_main(make_token(), FakeFirestore(data))
        self.assertEqual(r.code, 0, r.err)

        goals, todos = own_sorted(data, "Goal"), own_sorted(data, "TodoItem")
        self.assertEqual(self.load("Goal.json"), goals)
        self.assertEqual(self.load("TodoItem.json"), todos)
        for saved in self.load("TodoItem.json"):
            self.assertEqual(set(saved), {"name", "fields", "createTime", "updateTime"})
        goal_text = (self.raw / "Goal.json").read_bytes().decode("ascii")             # ensure_ascii=True: 비ASCII가 한 글자도 없다
        self.assertIn("\\uac74\\uac15", goal_text)                                    # "건강"

        manifest = self.load("manifest.json")
        self.assertEqual(set(manifest), {"complete", "collections", "uid", "extractedAt"})
        self.assertIs(manifest["complete"], True)
        self.assertEqual(manifest["collections"], {"Goal": len(goals), "TodoItem": len(todos)})
        self.assertEqual(manifest["uid"], UID)
        expected_time = datetime.datetime.fromtimestamp(NOW, tz=datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
        self.assertEqual(manifest["extractedAt"], expected_time)
        self.assertEqual(sorted(p.name for p in self.raw.iterdir()), ["Goal.json", "TodoItem.json", "manifest.json"])

    def test_lone_surrogate_is_saved_as_escape_instead_of_crashing_at_the_end(self):
        """Firestore 본문에 짝 없는 서로게이트가 있어도(\\ud800) 다 받은 뒤 저장에서 죽지 않는다. 원본 그대로 이스케이프로 남긴다."""
        data = make_data(goals=2, todos=3)
        data["TodoItem"][0]["fields"]["content"] = {"stringValue": "깨진 \ud800 글자"}
        data["Goal"][0]["fields"]["tags"] = {"arrayValue": {"values": [{"stringValue": "\udc00끝"}]}}
        r = self.run_main(make_token(), FakeFirestore(data))
        self.assertEqual(r.code, 0, r.err)
        self.assertNotIn("내부 오류", r.err)

        for name in ("Goal.json", "TodoItem.json", "manifest.json"):
            text = (self.raw / name).read_bytes().decode("ascii")            # 파일 전체가 ASCII
            self.assertNotIn("\ud800", text)
        self.assertIn("\\ud800", (self.raw / "TodoItem.json").read_text("ascii"))
        self.assertEqual(self.load("TodoItem.json"), own_sorted(data, "TodoItem"))       # 되읽으면 원본과 같다
        self.assertEqual(self.load("Goal.json"), own_sorted(data, "Goal"))
        self.assertEqual(sorted(p.name for p in self.raw.iterdir()), ["Goal.json", "TodoItem.json", "manifest.json"])

    def test_failure_midway_leaves_no_manifest_final_or_temp_files(self):
        data = make_data(goals=3, todos=612)
        fake = FakeFirestore(data, hook=lambda i, b: (401, error_body("expired", 401, "UNAUTHENTICATED")) if i == 3 else None)
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, extract.EXIT_TOKEN)
        self.assertEqual(len(fake.calls), 4)                      # Goal은 이미 받아 임시 파일로 써 둔 뒤다
        self.assert_raw_empty()

    def test_keyboard_interrupt_cleans_temp_files(self):
        data = make_data(goals=3, todos=612)
        fake = FakeFirestore(data, hook=lambda i, b: KeyboardInterrupt() if i == 2 else None)
        r = self.run_main(make_token(), fake)
        self.assertEqual(r.code, extract.EXIT_INTERRUPTED)
        self.assert_raw_empty()

    def test_existing_manifest_refused_before_asking_for_token(self):
        self.raw.mkdir()
        (self.raw / "manifest.json").write_text('{"complete": true, "old": 1}', "utf-8")
        before = (self.raw / "manifest.json").read_bytes()
        asked = []
        fake = FakeFirestore(make_data(1, 1))
        r = self.run_main(None, fake, read_token=lambda prompt: asked.append(prompt) or make_token())
        self.assertEqual(r.code, extract.EXIT_INPUT)
        self.assertIn("--force", r.err)
        self.assertEqual(asked, [])                               # 토큰을 묻지 않았다
        self.assertEqual(fake.calls, [])
        self.assertEqual((self.raw / "manifest.json").read_bytes(), before)

    def test_failed_force_run_keeps_previous_dump_and_successful_force_replaces_it(self):
        self.raw.mkdir()
        old = {"Goal.json": b'[{"name": "old-goal"}]', "TodoItem.json": b'[{"name": "old-todo"}]',
               "manifest.json": b'{"complete": true, "collections": {"Goal": 1, "TodoItem": 1}}'}
        for name, content in old.items():
            (self.raw / name).write_bytes(content)

        fake = FakeFirestore(make_data(2, 3), hook=lambda i, b: (401, error_body("expired", 401, "UNAUTHENTICATED")) if i == 2 else None)
        r = self.run_main(make_token(), fake, args=["--force"])
        self.assertEqual(r.code, extract.EXIT_TOKEN)
        self.assertEqual({p.name: p.read_bytes() for p in self.raw.iterdir()}, old)      # 옛 덤프 그대로, 임시 파일 없음

        r = self.run_main(make_token(), FakeFirestore(make_data(2, 3)), args=["--force"])
        self.assertEqual(r.code, 0, r.err)
        self.assertEqual(self.load("manifest.json")["collections"], {"Goal": 2, "TodoItem": 3})
        self.assertEqual(len(self.load("Goal.json")), 2)
        self.assertEqual(sorted(p.name for p in self.raw.iterdir()), ["Goal.json", "TodoItem.json", "manifest.json"])

    def test_success_prints_counts_elapsed_and_clears_clipboard_once(self):
        cleared = []
        r = self.run_main(make_token(), FakeFirestore(make_data(2, 3)), clear=lambda: cleared.append(1) or True)
        self.assertEqual(r.code, 0, r.err)
        self.assertEqual(cleared, [1])
        self.assertIn("Goal 2건, TodoItem 3건", r.out)
        self.assertIn("소요", r.out)
        self.assertIn("토큰 남은 수명", r.out)
        self.assertIn("클립보드를 비웠다", r.out)

    def test_clipboard_is_cleared_once_on_failure_too_and_no_warning_then(self):
        cleared = []
        fake = FakeFirestore(make_data(1, 1), hook=lambda i, b: (403, error_body("no", 403, "PERMISSION_DENIED")))
        r = self.run_main(make_token(), fake, clear=lambda: cleared.append(1) or True)
        self.assertEqual(r.code, extract.EXIT_REMOTE)
        self.assertEqual(cleared, [1])
        self.assertIn("클립보드를 비웠다", r.out)
        self.assertNotIn("클립보드에 토큰이 남아 있을 수 있다", r.err)

    def test_clipboard_is_cleared_on_every_failure_path_after_the_token_was_read(self):
        def mid_401(i, b):
            return (401, error_body("expired", 401, "UNAUTHENTICATED")) if i == 3 else None

        cases = (
            ("401", FakeFirestore(make_data(2, 612), mid_401), make_token(), extract.EXIT_TOKEN),
            ("Ctrl-C", FakeFirestore(make_data(2, 612), lambda i, b: KeyboardInterrupt() if i == 2 else None),
             make_token(), extract.EXIT_INTERRUPTED),
            ("형식이 틀린 토큰", FakeFirestore(make_data(1, 1)), "이건-JWT가-아니다", extract.EXIT_INPUT),
            ("수명 부족", FakeFirestore(make_data(1, 1)), make_token(ttl=60), extract.EXIT_TOKEN),
            ("내부 오류", FakeFirestore(make_data(1, 1), lambda i, b: RuntimeError("boom")), make_token(),
             extract.EXIT_INTERNAL),
        )
        for name, fake, token, expected in cases:
            with self.subTest(name):
                cleared = []
                r = self.run_main(token, fake, clear=lambda: cleared.append(1) or True, raw=self.tmp / ("raw-" + name))
                self.assertEqual(r.code, expected, r.err)
                self.assertEqual(cleared, [1])
                self.assertNotIn("클립보드에 토큰이 남아 있을 수 있다", r.err)

    def test_clipboard_failure_to_clear_still_warns_once(self):
        fake = FakeFirestore(make_data(1, 1), hook=lambda i, b: (403, error_body("no", 403, "PERMISSION_DENIED")))
        calls = []
        r = self.run_main(make_token(), fake, clear=lambda: calls.append(1) or False)     # 비우지 못했다(macOS가 아님 등)
        self.assertEqual(calls, [1])                                                       # 두 번 시도하지 않는다
        self.assertNotIn("클립보드를 비웠다", r.out)
        self.assertEqual(r.err.count("클립보드에 토큰이 남아 있을 수 있다"), 1)

    def test_clipboard_clear_that_raises_does_not_hide_the_original_error(self):
        def broken():
            raise OSError("pbcopy 없음")
        fake = FakeFirestore(make_data(1, 1), hook=lambda i, b: (403, error_body("no", 403, "PERMISSION_DENIED")))
        r = self.run_main(make_token(), fake, clear=broken)
        self.assertEqual(r.code, extract.EXIT_REMOTE)
        self.assertIn("403", r.err)
        self.assertIn("클립보드에 토큰이 남아 있을 수 있다", r.err)

    def test_clipboard_is_left_alone_when_no_token_was_read(self):
        """토큰을 읽기 전에 끝나면(이미 받은 덤프 거절, 프롬프트에서 Ctrl-C, 입력 실패) 클립보드는 건드리지 않는다."""
        self.raw.mkdir()
        (self.raw / "manifest.json").write_text('{"complete": true}', "utf-8")
        cleared = []
        r = self.run_main(None, FakeFirestore(make_data(1, 1)), clear=lambda: cleared.append(1) or True)
        self.assertEqual(r.code, extract.EXIT_INPUT)
        self.assertEqual(cleared, [])
        self.assertNotIn("클립보드", r.out + r.err)

        def interrupted(prompt):
            raise KeyboardInterrupt
        r = self.run_main(None, FakeFirestore(make_data(1, 1)), clear=lambda: cleared.append(1) or True,
                          read_token=interrupted, args=["--force"])
        self.assertEqual(r.code, extract.EXIT_INTERRUPTED)
        self.assertEqual(cleared, [])
        self.assertNotIn("클립보드", r.out + r.err)

    def test_empty_results_warn_but_still_write_dump(self):
        r = self.run_main(make_token(), FakeFirestore(make_data(0, 0)))
        self.assertEqual(r.code, 0, r.err)
        self.assertIn("경고", r.out)
        self.assertEqual(self.load("manifest.json")["collections"], {"Goal": 0, "TodoItem": 0})


# ---------------------------------------------------------------- extract -> transform 이음매

FIXTURE_UID = "fixture-uid"


def fixture_data(name):
    """tests/fixtures/<name>의 raw 문서를 가짜 Firestore의 데이터로 만든다. 소유자 필드가 없는 문서에는 채우고(필터가 걸리려면 있어야 한다),
    남의 문서도 하나씩 섞는다(받기 단계가 걸러야 변환이 '다른 소유자'로 멈추지 않는다)."""
    data = {}
    for collection in ("Goal", "TodoItem"):
        field = "userID" if collection == "Goal" else "writerID"
        docs = json.loads((FIXTURES / name / (collection + ".json")).read_text("utf-8"))
        for doc in docs:
            doc["fields"].setdefault(field, {"stringValue": FIXTURE_UID})
        foreign = json.loads(json.dumps(docs[0]))
        foreign["name"] = doc_name(collection, "zz-foreign")
        foreign["fields"][field] = {"stringValue": OTHER_UID}
        data[collection] = docs + [foreign]
    return data


class ExtractToTransformTests(ExtractTestCase):
    """extract.py가 쓴 raw/를 그대로 transform.py가 읽어 끝까지 변환해야 한다(두 도구 사이의 이음매)."""

    def extract_then_transform(self, name):
        data = fixture_data(name)
        r = self.run_main(make_token(uid=FIXTURE_UID), FakeFirestore(data))
        self.assertEqual(r.code, 0, r.err)

        out = self.tmp / "out"
        so, se = io.StringIO(), io.StringIO()
        code = transform.main(["--raw", str(self.raw), "--out", str(out)], stdout=so, stderr=se)
        self.assertEqual(code, 0, se.getvalue())
        changes = json.loads((out / "changes.json").read_text("utf-8"))
        report = json.loads((out / "report.json").read_text("utf-8"))

        # 받기를 거치지 않고 같은 문서(이름순)를 곧바로 변환한 결과와 같다: 저장하고 다시 읽으며 잃은 것이 없다
        direct = self.tmp / "direct"
        direct.mkdir()
        mine = {c: sorted((d for d in data[c] if d["name"].rsplit("/", 1)[1] != "zz-foreign"), key=lambda d: d["name"])
                for c in data}
        for collection, docs in mine.items():
            (direct / (collection + ".json")).write_text(json.dumps(docs), "utf-8")
        (direct / "manifest.json").write_text(json.dumps(
            {"complete": True, "collections": {c: len(d) for c, d in mine.items()}, "uid": FIXTURE_UID}), "utf-8")
        direct_changes, direct_report = transform.convert(direct)
        self.assertEqual(changes, direct_changes)
        self.assertEqual(report["polished"], direct_report["polished"])
        return changes, report

    def test_basic_fixture_goes_through_extract_and_transform(self):
        changes, report = self.extract_then_transform("basic")
        self.assertEqual((len(changes["categories"]), len(changes["todos"])), (5, 8))
        self.assertEqual(report["polished"]["removedUnpairedSurrogates"], 0)

    def test_tricky_fixture_with_lone_surrogates_goes_through_extract_and_transform(self):
        raw_text = "".join((FIXTURES / "tricky" / n).read_text("utf-8") for n in ("Goal.json", "TodoItem.json"))
        self.assertIn("\\ud800", raw_text)                              # 픽스처에 짝 없는 서로게이트가 실제로 있다
        changes, report = self.extract_then_transform("tricky")
        self.assertEqual((len(changes["categories"]), len(changes["todos"])), (5, 16))
        self.assertGreater(report["polished"]["removedUnpairedSurrogates"], 0)      # 변환이 기존 규칙대로 지웠다
        for record in changes["categories"] + changes["todos"]:
            json.dumps(record).encode("ascii")
            (record.get("name") or record.get("title")).encode("utf-8")             # 결과에 서로게이트가 남지 않았다


# ---------------------------------------------------------------- 토큰이 새지 않는다

class SecretLeakTests(ExtractTestCase):
    def markers(self, token):
        parts = token.split(".")
        found = [token] + [p for p in parts[1:] if len(p) > 8]
        return [m.encode("utf-8") for m in found]

    def test_password_never_written(self):
        """이름은 계획 그대로 두었지만 대상은 토큰이다. 모든 경로에서 만들어진 파일·표준 출력/오류·예외 메시지에 토큰이 없어야 한다."""
        def echo(status, code, name):
            return lambda token: FakeFirestore(make_data(2, 5), hook=lambda i, b: (status, error_body("rejected " + token, code, name)))

        def mid_401(token):
            return FakeFirestore(make_data(2, 612), hook=lambda i, b: (401, error_body("bad " + token, 401, "UNAUTHENTICATED")) if i == 3 else None)

        def mid_error_element(token):
            def hook(i, b):
                if i == 3:
                    return 200, json.dumps([{"error": {"code": 500, "message": "boom " + token}}]).encode()
            return FakeFirestore(make_data(2, 612), hook)

        def internal_error(token):
            return FakeFirestore(make_data(2, 5), hook=lambda i, b: ValueError("secret " + token))

        scenarios = [
            # (이름, 토큰 만들기, 전송 만들기, 기대 종료 코드, 직접 run도 시험하는가)
            ("success", lambda: make_token(tag="S1"), lambda t: FakeFirestore(make_data(2, 5)), 0, True),
            ("probe_403_echo", lambda: make_token(tag="S2"), echo(403, 403, "PERMISSION_DENIED"), 3, True),
            ("probe_401_echo", lambda: make_token(tag="S3"), echo(401, 401, "UNAUTHENTICATED"), 4, True),
            ("mid_401_echo", lambda: make_token(tag="S4"), mid_401, 4, True),
            ("mid_error_element_echo", lambda: make_token(tag="S5"), mid_error_element, 3, True),
            ("retries_exhausted_echo", lambda: make_token(tag="S6"), echo(503, 503, "UNAVAILABLE"), 3, True),
            ("network_down", lambda: make_token(tag="S7"), lambda t: FakeFirestore(make_data(1, 1), hook=lambda i, b: extract.NetworkError("URLError")), 3, True),
            ("wrong_aud", lambda: make_token(tag="S8", aud="other"), lambda t: FakeFirestore(make_data(1, 1)), 2, True),
            ("short_lifetime", lambda: make_token(tag="S9", ttl=100), lambda t: FakeFirestore(make_data(1, 1)), 4, True),
            ("malformed", lambda: "not-a-jwt-SECRET-VALUE-0123456789", lambda t: FakeFirestore(make_data(1, 1)), 2, True),
            ("internal_error", lambda: make_token(tag="SA"), internal_error, 5, False),
            ("interrupt", lambda: make_token(tag="SB"), lambda t: FakeFirestore(make_data(1, 1), hook=lambda i, b: KeyboardInterrupt()), 130, False),
        ]
        for name, make_secret, make_transport, want_code, direct in scenarios:
            with self.subTest(scenario=name):
                token = make_secret()
                raw = self.tmp / ("raw-" + name)
                r = self.run_main(token, make_transport(token), raw=raw)
                self.assertEqual(r.code, want_code, "%s: %s" % (name, r.err))
                texts = [r.out, r.err]

                if direct:
                    error = self.run_direct(token, make_transport(token), self.tmp / ("direct-" + name))
                    if want_code != 0:
                        self.assertIsNotNone(error, name)
                        texts += [str(error), repr(error)]
                        texts += traceback.format_exception(type(error), error, error.__traceback__)

                haystack = "\n".join(texts).encode("utf-8") + b"\n" + tree_bytes(self.tmp)
                for marker in self.markers(token) + [token.encode("utf-8")]:
                    self.assertNotIn(marker, haystack, "%s: 토큰 조각이 출력·파일에 남았다" % name)
                if name == "success":
                    self.assertTrue((raw / "manifest.json").exists())
                else:
                    self.assertFalse(raw.exists() and any(raw.iterdir()), "%s: 실패했는데 파일이 남았다" % name)

    def test_server_error_body_is_truncated(self):
        huge = error_body("x" * 50000, 403, "PERMISSION_DENIED")
        fake = FakeFirestore(make_data(1, 1), hook=lambda i, b: (403, huge))
        r = self.run_main(make_token(), fake)
        self.assertLess(len(r.err), 4000)
        self.assertIn("생략", r.err)


# ---------------------------------------------------------------- 기본 배선

class DefaultWiringTests(ExtractTestCase):
    """주입 없이 main()을 부른다. 기본 시계(time.time)·기본 sleep·모듈 함수 연결·프롬프트 전달이 이어지는지 본다.
    전송·토큰 입력·클립보드는 모듈 수준에서 가짜로 바꾼다(실제 호출은 setUp이 막는다)."""

    def test_main_without_injected_dependencies(self):
        token = make_token(ttl=time.time() + 3600 - NOW)         # 진짜 시계 기준으로 한 시간짜리
        fake = FakeFirestore(make_data(2, 3))
        prompts, cleared = [], []

        def fake_read_secret(prompt):
            prompts.append(prompt)
            return token

        out, err = io.StringIO(), io.StringIO()
        with mock.patch.object(extract, "urllib_transport", fake), \
                mock.patch.object(extract, "read_secret", fake_read_secret), \
                mock.patch.object(extract, "clear_clipboard", lambda: cleared.append(1) or True):
            code = extract.main(["--raw", str(self.raw)], stdout=out, stderr=err)

        self.assertEqual(code, 0, err.getvalue())
        self.assertEqual(prompts, [extract.PROMPT])
        self.assertEqual(cleared, [1])
        self.assertEqual(len(fake.calls), 3)
        self.assertEqual(self.load("manifest.json")["collections"], {"Goal": 2, "TodoItem": 3})
        self.assertNotIn(token, out.getvalue() + err.getvalue())

    def test_default_raw_dir_is_next_to_the_script(self):
        seen = []
        with mock.patch.object(extract, "run", lambda args, env: seen.append(args) or 0):
            self.assertEqual(extract.main([], stdout=io.StringIO(), stderr=io.StringIO()), 0)
        self.assertEqual(Path(seen[0].raw), TOOL_DIR / "raw")
        self.assertFalse(seen[0].force)


# ---------------------------------------------------------------- 터미널 입력

class ReadSecretTests(ExtractTestCase):
    def open_pty(self):
        try:
            import pty
            master, slave = pty.openpty()
            path = os.ttyname(slave)
        except (ImportError, OSError, AttributeError) as e:
            self.skipTest("pty를 쓸 수 없다: %s" % e)
        self.addCleanup(os.close, master)
        self.addCleanup(os.close, slave)
        return master, slave, path

    @staticmethod
    def read_until(master, needle, timeout):
        buf = b""
        deadline = time.time() + timeout
        while needle not in buf and time.time() < deadline:
            if select.select([master], [], [], 0.2)[0]:
                buf += os.read(master, 4096)
        return buf

    @staticmethod
    def drain(master, wait):
        buf = b""
        while select.select([master], [], [], wait)[0]:
            try:
                chunk = os.read(master, 4096)
            except OSError:
                break
            if not chunk:
                break
            buf += chunk
        return buf

    def feed_and_read(self, secret_text, terminator=b"\r"):
        master, slave, path = self.open_pty()
        before = termios.tcgetattr(slave)
        result = {}

        def reader():
            try:
                result["value"] = REAL_READ_SECRET("토큰> ", tty_path=path)
            except BaseException as e:           # noqa: B902 - 스레드 밖에서 단언한다
                result["error"] = e
        thread = threading.Thread(target=reader, daemon=True)
        thread.start()
        shown = self.read_until(master, "토큰> ".encode("utf-8"), 10)
        self.assertIn("토큰> ".encode("utf-8"), shown, "프롬프트가 나오지 않았다")
        data = secret_text.encode("ascii") + terminator          # 프롬프트가 보인 뒤에 붙여넣는다(먼저 쓰면 TCSAFLUSH가 버린다)
        for i in range(0, len(data), 256):
            os.write(master, data[i:i + 256])
        thread.join(20)
        self.assertFalse(thread.is_alive(), "입력이 끝나지 않았다(줄 버퍼 한계에 걸렸을 수 있다)")
        self.assertNotIn("error", result, repr(result.get("error")))
        shown += self.drain(master, 0.3)
        self.assertEqual(termios.tcgetattr(slave), before, "터미널 설정이 되돌려지지 않았다")
        return result["value"], shown

    def test_long_token_is_not_truncated_and_not_echoed(self):
        token = "x" * 1000 + "." + "y" * 2000 + "." + "z" * 998        # 4000자: getpass라면 1024자에서 멈춘다
        self.assertEqual(len(token), 4000)
        value, shown = self.feed_and_read(token)
        self.assertEqual(value, token)
        for fragment in (b"xxxxx", b"yyyyy", b"zzzzz"):
            self.assertNotIn(fragment, shown, "붙여넣은 글이 화면에 에코됐다")

    def test_lf_terminator_and_trailing_text_after_newline(self):
        token = make_token()
        value, shown = self.feed_and_read(token, terminator=b"\n")
        self.assertEqual(value, token)

    def test_cannot_open_terminal_gives_guidance_not_traceback(self):
        with self.assertRaises(extract.InputProblem) as ctx:
            REAL_READ_SECRET("p> ", tty_path=str(self.tmp / "no-such-tty"))
        self.assertIn("터미널", str(ctx.exception))

    def test_path_that_is_not_a_terminal_gives_guidance(self):
        with self.assertRaises(extract.InputProblem) as ctx:
            REAL_READ_SECRET("p> ", tty_path=os.devnull)
        self.assertIn("터미널", str(ctx.exception))


# ---------------------------------------------------------------- 실제 전송·클립보드 함수(로컬만)

class _Handler(http.server.BaseHTTPRequestHandler):
    seen = []

    def log_message(self, *args):
        pass

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length)
        type(self).seen.append((self.path, dict(self.headers), body))
        if self.path == "/ok":
            self.send_response(200)
            payload = b'[{"readTime": "t"}]'
        elif self.path == "/limited":
            self.send_response(429)
            payload = b'{"error": {"code": 429}}'
        elif self.path == "/redirect":
            self.send_response(302)
            self.send_header("Location", "/ok")
            payload = b"moved"
        else:
            self.send_response(404)
            payload = b"missing"
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


class RealTransportTests(unittest.TestCase):
    """127.0.0.1의 임시 서버만 상대한다."""

    def setUp(self):
        _Handler.seen = []
        self.server = http.server.HTTPServer(("127.0.0.1", 0), _Handler)
        self.base = "http://127.0.0.1:%d" % self.server.server_address[1]
        thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)

    def post(self, path):
        return REAL_TRANSPORT(self.base + path, b'{"a": 1}', {"Authorization": "Bearer t", "Content-Type": "application/json"})

    def test_returns_status_and_body_and_sends_headers(self):
        self.assertEqual(self.post("/ok"), (200, b'[{"readTime": "t"}]'))
        path, headers, body = _Handler.seen[0]
        self.assertEqual(headers["Authorization"], "Bearer t")
        self.assertEqual(headers["Content-Type"], "application/json")
        self.assertEqual(body, b'{"a": 1}')

    def test_http_error_status_is_returned_not_raised(self):
        self.assertEqual(self.post("/limited")[0], 429)
        self.assertEqual(self.post("/other")[0], 404)

    def test_redirect_is_not_followed(self):
        status, body = self.post("/redirect")
        self.assertEqual(status, 302)
        self.assertEqual([p for p, _, _ in _Handler.seen], ["/redirect"])      # Authorization이 /ok로 넘어가지 않았다

    def test_connection_refused_becomes_network_error(self):
        sock = socket.socket()
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        sock.close()
        with self.assertRaises(extract.NetworkError):
            REAL_TRANSPORT("http://127.0.0.1:%d/x" % port, b"{}", {})


class ClipboardTests(unittest.TestCase):
    def test_clears_with_empty_pbcopy_on_macos(self):
        with mock.patch.object(sys, "platform", "darwin"), mock.patch("subprocess.run") as run:
            run.return_value = mock.Mock(returncode=0)
            self.assertTrue(REAL_CLEAR_CLIPBOARD())
        args, kwargs = run.call_args
        self.assertEqual(args[0], ["pbcopy"])
        self.assertEqual(kwargs["input"], b"")

    def test_failure_is_ignored(self):
        with mock.patch.object(sys, "platform", "darwin"), mock.patch("subprocess.run", side_effect=FileNotFoundError):
            self.assertFalse(REAL_CLEAR_CLIPBOARD())

    def test_other_platforms_do_nothing(self):
        with mock.patch.object(sys, "platform", "linux"), mock.patch("subprocess.run") as run:
            self.assertFalse(REAL_CLEAR_CLIPBOARD())
        run.assert_not_called()


if __name__ == "__main__":
    unittest.main()
