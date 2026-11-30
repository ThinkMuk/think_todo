"""transform.py / uuid5.py 테스트. 픽스처는 가짜 데이터이고 todo mate 서비스에는 요청하지 않는다."""
import datetime
import io
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOL_DIR = HERE.parent
sys.path.insert(0, str(TOOL_DIR))

import transform  # noqa: E402
import uuid5  # noqa: E402

FIXTURES = HERE / "fixtures"
EMOJI = "\U0001F600"

CONTRACT_NAMESPACE = "4a8a90ee-3372-595a-9127-3a071a77329e"
ROUTINE_ID = "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b"


# ---------------------------------------------------------------- 도구

def tid(doc_id):
    return uuid5.todomate_id(doc_id)


def iso(ms):
    """기대값 계산용. 구현과 다른 방식(fromtimestamp)으로 만든다."""
    dt = datetime.datetime.fromtimestamp(ms / 1000, datetime.timezone.utc)
    return dt.strftime("%Y-%m-%dT%H:%M:%S.") + "%03dZ" % (ms % 1000)


def units(s):
    """엄격한 UTF-16 길이. 짝 없는 서로게이트가 있으면 UnicodeEncodeError."""
    return len(s.encode("utf-16-le")) // 2


def by_id(records, doc_id):
    wanted = tid(doc_id)
    found = [r for r in records if r["id"] == wanted]
    assert len(found) == 1, "%s: %d건" % (doc_id, len(found))
    return found[0]


UUID_RE = r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"
TS_RE = r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z"
DATE_RE = r"[0-9]{4}-[0-9]{2}-[0-9]{2}"
COMMON = ["id", "createdAt", "updatedAt", "deletedAt"]
CATEGORY_KEYS = COMMON + ["name", "color", "sortOrder"]
TODO_KEYS = COMMON + ["date", "title", "memo", "categoryId", "isDone", "doneAt", "sortOrder", "routineId"]


def strict_problems(changes):
    """transform.validate_changes와 따로, 서버 PushRequestParser/SyncFormats를 보고 손으로 쓴 검사."""
    problems = []

    def ts_ok(s):
        if not isinstance(s, str) or not re.fullmatch(TS_RE, s) or s.startswith("0000"):
            return False
        try:
            datetime.datetime.strptime(s, "%Y-%m-%dT%H:%M:%S.%fZ")
        except ValueError:
            return False
        return True

    def text_ok(s, lo, hi):
        if not isinstance(s, str) or "\x00" in s:
            return False
        try:
            n = units(s)
        except UnicodeEncodeError:
            return False
        return lo <= n <= hi

    def int32(v):
        return type(v) is int and -2**31 <= v <= 2**31 - 1

    if sorted(changes) != ["categories", "routineSkips", "routines", "todos"]:
        problems.append("top-level keys %s" % sorted(changes))
    for kind, keys in (("categories", CATEGORY_KEYS), ("todos", TODO_KEYS)):
        for i, r in enumerate(changes[kind]):
            where = "%s[%d]" % (kind, i)
            if list(r) != keys:
                problems.append("%s keys %s" % (where, list(r)))
                continue
            if not re.fullmatch(UUID_RE, r["id"]):
                problems.append(where + ".id")
            for k in ("createdAt", "updatedAt"):
                if not ts_ok(r[k]):
                    problems.append("%s.%s=%r" % (where, k, r[k]))
            if r["deletedAt"] is not None and not ts_ok(r["deletedAt"]):
                problems.append(where + ".deletedAt")
            if not int32(r["sortOrder"]):
                problems.append(where + ".sortOrder")
            if kind == "categories":
                if not text_ok(r["name"], 1, 50):
                    problems.append(where + ".name")
                if not re.fullmatch(r"#[0-9A-F]{6}", r["color"]):
                    problems.append(where + ".color=%r" % r["color"])
            else:
                if not re.fullmatch(DATE_RE, r["date"]) or r["date"].startswith("0000"):
                    problems.append(where + ".date")
                else:
                    datetime.date.fromisoformat(r["date"])
                if not text_ok(r["title"], 1, 200):
                    problems.append(where + ".title")
                if r["memo"] is not None and not text_ok(r["memo"], 0, 10**9):
                    problems.append(where + ".memo")
                for k in ("categoryId", "routineId"):
                    if r[k] is not None and not re.fullmatch(UUID_RE, r[k]):
                        problems.append("%s.%s" % (where, k))
                if type(r["isDone"]) is not bool:
                    problems.append(where + ".isDone")
                if r["isDone"] != (r["doneAt"] is not None):
                    problems.append(where + ".isDone/doneAt")
                if r["doneAt"] is not None and not ts_ok(r["doneAt"]):
                    problems.append(where + ".doneAt")
    for k in ("routines", "routineSkips"):
        if changes[k] != []:
            problems.append(k + " not empty")
    return problems


class RawCase(unittest.TestCase):
    """픽스처 폴더를 임시 폴더로 복사해 고쳐 쓰는 도우미."""

    def tmp(self):
        d = Path(tempfile.mkdtemp(prefix="m3test-"))
        self.addCleanup(shutil.rmtree, d, True)
        return d

    def raw_variant(self, name="basic", mutate=None, manifest=None, drop_manifest=False, fix_counts=True):
        raw = self.tmp() / "raw"
        shutil.copytree(FIXTURES / name, raw)
        goals = json.loads((raw / "Goal.json").read_text("utf-8"))
        todos = json.loads((raw / "TodoItem.json").read_text("utf-8"))
        man = json.loads((raw / "manifest.json").read_text("utf-8"))
        if mutate:
            mutate(goals, todos)
        if fix_counts:
            man["collections"] = {"Goal": len(goals), "TodoItem": len(todos)}
        if manifest:
            manifest(man)
        (raw / "Goal.json").write_text(json.dumps(goals), "utf-8")
        (raw / "TodoItem.json").write_text(json.dumps(todos), "utf-8")
        if drop_manifest:
            (raw / "manifest.json").unlink()
        else:
            (raw / "manifest.json").write_text(json.dumps(man), "utf-8")
        return raw

    def convert(self, name="basic"):
        return transform.convert(FIXTURES / name)

    def cli(self, raw, out=None, expect=None):
        """transform.main을 호출하고 (코드, 표준출력, 표준에러, out 경로)를 돌려준다."""
        out = out or (self.tmp() / "out")
        so, se = io.StringIO(), io.StringIO()
        code = transform.main(["--raw", str(raw), "--out", str(out)], stdout=so, stderr=se)
        if expect is not None:
            self.assertEqual(code, expect, se.getvalue())
        return code, so.getvalue(), se.getvalue(), out


def find_doc(docs, doc_id):
    for d in docs:
        if d["name"].rsplit("/", 1)[1] == doc_id:
            return d
    raise KeyError(doc_id)


class Uuid5Test(unittest.TestCase):
    def test_uuid5_matches_contract_vectors(self):
        self.assertEqual(uuid5.NAMESPACE, CONTRACT_NAMESPACE)
        self.assertEqual(uuid5.uuid5_str("todo:%s:2026-12-01" % ROUTINE_ID), "bf84153c-1d2b-50b8-acf4-221ed950b28f")
        self.assertEqual(uuid5.uuid5_str("skip:%s:2026-12-01" % ROUTINE_ID), "5de3893f-5225-56d7-83f0-7241ad397270")

    def test_todomate_id_is_namespaced_lowercase_and_stable(self):
        self.assertEqual(uuid5.todomate_id("fixture-goal-a"), "11039947-2d9d-56c0-800f-775192a4946c")
        self.assertEqual(uuid5.todomate_id("한글문서"), "dbcdf969-3343-577e-8eca-a0e723116111")
        self.assertEqual(uuid5.todomate_id("ABC"), uuid5.todomate_id("ABC").lower())
        self.assertNotEqual(uuid5.todomate_id("ABC"), uuid5.todomate_id("abc"))


class HelperTest(unittest.TestCase):
    def test_utf16_len_counts_code_units(self):
        self.assertEqual(transform.utf16_len("abc"), 3)
        self.assertEqual(transform.utf16_len("가나"), 2)
        self.assertEqual(transform.utf16_len(EMOJI), 2)
        self.assertEqual(transform.utf16_len("\ud800"), 1)

    def test_truncate_never_splits_a_surrogate_pair(self):
        s = "a" * 199 + EMOJI + "tail"
        self.assertEqual(units(transform.truncate_utf16(s, 200)), 199)
        s = "a" * 198 + EMOJI + "tail"
        self.assertEqual(transform.truncate_utf16(s, 200), "a" * 198 + EMOJI)
        self.assertEqual(transform.truncate_utf16("short", 200), "short")

    def test_clean_text_removes_nul_and_unpaired_surrogates(self):
        self.assertEqual(transform.clean_text("a\u0000b\ud800c\udc00d"), ("abcd", 1, 2))
        # 이어 붙은 high+low 코드포인트는 짝이 맞으므로 남긴다
        self.assertEqual(transform.clean_text("x😀y"), ("x%sy" % EMOJI, 0, 0))
        self.assertEqual(transform.clean_text("정상 " + EMOJI), ("정상 " + EMOJI, 0, 0))

    def test_format_ms_is_integer_based_and_padded(self):
        self.assertEqual(transform.format_ms(0), "1970-01-01T00:00:00.000Z")
        self.assertEqual(transform.format_ms(-1), "1969-12-31T23:59:59.999Z")
        self.assertEqual(transform.format_ms(-62135596800000), "0001-01-01T00:00:00.000Z")
        self.assertEqual(transform.format_ms(253402300799999), "9999-12-31T23:59:59.999Z")
        with self.assertRaises(ValueError):
            transform.format_ms(253402300800000)
        with self.assertRaises(ValueError):
            transform.format_ms(-62135596800001)


class NormalizeTextTest(unittest.TestCase):
    def normalize(self, raw, limit):
        polished = transform.new_polished()
        text = transform.normalize_text(raw, limit, "(제목 없음)", polished, "todoTitleTruncated", "todoTitleEmptyReplaced")
        return text, polished

    def test_whitespace_left_at_the_cut_is_removed(self):
        for gap in (" ", "\t", " \n ", "\u3000"):
            with self.subTest(repr(gap)):
                raw = "a" * (200 - len(gap)) + gap + "tail"          # 200 코드 단위에서 자르면 끝이 공백이다
                text, polished = self.normalize(raw, 200)
                self.assertEqual(text, "a" * (200 - len(gap)))
                self.assertEqual(text, text.rstrip())
                self.assertEqual(polished["todoTitleTruncated"], 1)
                self.assertEqual(polished["todoTitleEmptyReplaced"], 0)

    def test_cut_without_trailing_whitespace_is_unchanged(self):
        text, polished = self.normalize("a" * 250, 200)
        self.assertEqual(text, "a" * 200)
        self.assertEqual(polished["todoTitleTruncated"], 1)

    def test_empty_after_the_cut_uses_the_empty_text_rule(self):
        # 서로게이트 쌍은 쪼개지 않으므로 한도(1)가 첫 글자(2 단위)보다 작으면 자른 결과가 비어 버린다
        text, polished = self.normalize(EMOJI + "x", 1)
        self.assertEqual(text, "(제목 없음)")
        self.assertEqual(polished["todoTitleEmptyReplaced"], 1)
        self.assertEqual(polished["todoTitleTruncated"], 0)

    def test_blank_input_still_uses_the_empty_text_rule(self):
        text, polished = self.normalize("  \n ", 200)
        self.assertEqual((text, polished["todoTitleEmptyReplaced"], polished["todoTitleTruncated"]), ("(제목 없음)", 1, 0))


class ConvertTest(RawCase):
    def test_goal_becomes_category(self):
        changes, report = self.convert()
        cats = changes["categories"]
        self.assertEqual(len(cats), 5)
        b = by_id(cats, "fixture-goal-b")
        self.assertEqual(list(b), CATEGORY_KEYS)
        self.assertEqual(b["name"], "공부")
        self.assertEqual(b["color"], "#2196F3")
        self.assertEqual(b["sortOrder"], 0)
        self.assertIsNone(b["deletedAt"])
        # 메타데이터 시각: 밀리초 3자리로 자른다(반올림 아님)
        self.assertEqual(b["createdAt"], "2025-03-01T09:00:00.123Z")
        self.assertEqual(b["updatedAt"], "2025-03-02T10:00:00.999Z")
        a = by_id(cats, "fixture-goal-a")
        self.assertEqual((a["createdAt"], a["updatedAt"]), ("2025-03-03T09:00:00.000Z", "2025-03-04T10:00:00.000Z"))
        # priority 내림차순, 동률은 문서 id 순, priority 없으면 0
        order = {r["id"]: r["sortOrder"] for r in cats}
        self.assertEqual([order[tid(i)] for i in (
            "fixture-goal-b", "fixture-goal-a", "fixture-goal-d", "fixture-goal-e", "fixture-goal-f")], [0, 1, 2, 3, 4])
        # color 정수는 하위 24비트
        self.assertEqual(by_id(cats, "fixture-goal-d")["color"], "#FF0000")
        self.assertEqual(by_id(cats, "fixture-goal-e")["color"], "#0000FF")
        # 색이 없으면 기본색, 메타데이터가 없으면 고정 상수
        f = by_id(cats, "fixture-goal-f")
        self.assertEqual(f["color"], "#F2C94C")
        self.assertEqual((f["createdAt"], f["updatedAt"]), (transform.FALLBACK_TIMESTAMP,) * 2)
        self.assertEqual(report["output"]["categories"], 5)

    def test_terminated_goal_stays_as_normal_category(self):
        changes, report = self.convert()
        e = by_id(changes["categories"], "fixture-goal-e")
        self.assertEqual(e["name"], "끝난 목표")
        self.assertIsNone(e["deletedAt"])
        self.assertEqual(report["links"]["terminatedGoals"], 1)

    def test_dated_todo_becomes_todo(self):
        changes, report = self.convert()
        todos = changes["todos"]
        self.assertEqual(len(todos), 8)
        t1 = by_id(todos, "fixture-todo-01")
        self.assertEqual(list(t1), TODO_KEYS)
        self.assertEqual(t1["date"], "2025-12-01")
        self.assertEqual(t1["title"], "스쿼트 50개")
        self.assertIsNone(t1["memo"])
        self.assertEqual(t1["categoryId"], tid("fixture-goal-b"))
        self.assertTrue(t1["isDone"])
        self.assertEqual(t1["doneAt"], iso(1764590400000))
        self.assertEqual(t1["createdAt"], iso(1764500000000))           # createTime 필드
        self.assertEqual(t1["updatedAt"], "2025-12-01T12:00:00.250Z")   # 메타데이터 updateTime
        self.assertIsNone(t1["deletedAt"])
        self.assertIsNone(t1["routineId"])

        t2 = by_id(todos, "fixture-todo-02")
        self.assertEqual((t2["title"], t2["memo"]), ("책 읽기", "30쪽"))
        self.assertFalse(t2["isDone"])
        self.assertIsNone(t2["doneAt"])                                  # 미완료의 doneTime은 버린다

        # 같은 날 안의 sortOrder: (createTime 필드, 문서 id) 순. 필드가 없으면 메타데이터 createTime으로 대신한다
        day1 = ["fixture-todo-02", "fixture-todo-01", "fixture-todo-04", "fixture-todo-03"]
        self.assertEqual([by_id(todos, i)["sortOrder"] for i in day1], [0, 1, 2, 3])
        self.assertEqual(by_id(todos, "fixture-todo-05")["sortOrder"], 0)   # 다른 날짜는 0부터 다시
        self.assertEqual(by_id(todos, "fixture-todo-06")["sortOrder"], 1)

        # 완료인데 doneTime 없음 -> doneAt = updatedAt
        t4 = by_id(todos, "fixture-todo-04")
        self.assertTrue(t4["isDone"])
        self.assertEqual(t4["doneAt"], t4["updatedAt"])
        self.assertEqual(t4["updatedAt"], "2025-12-01T09:09:09.123Z")
        # isDone이 없으면 completed
        t5 = by_id(todos, "fixture-todo-05")
        self.assertTrue(t5["isDone"])
        self.assertEqual(t5["doneAt"], iso(1764700000000))
        # createTime 필드도 메타데이터도 없으면 그 날짜 00:00 UTC, updatedAt은 createdAt
        t7 = by_id(todos, "fixture-todo-07")
        self.assertEqual(t7["date"], "2024-02-29")
        self.assertEqual((t7["createdAt"], t7["updatedAt"]), ("2024-02-29T00:00:00.000Z",) * 2)
        self.assertEqual(t7["memo"], "메모 있음")
        # 날짜는 sortOrder, 날짜순으로 정렬되어 나온다
        self.assertEqual([t["date"] for t in todos], sorted(t["date"] for t in todos))
        self.assertEqual(report["skipped"]["todoWithoutDate"], 2)
        self.assertEqual(report["output"]["todos"], 8)

    def test_unknown_goal_id_gets_null_category(self):
        changes, report = self.convert()
        todos = changes["todos"]
        self.assertIsNone(by_id(todos, "fixture-todo-06")["categoryId"])   # 목록에 없는 goalID
        self.assertIsNone(by_id(todos, "fixture-todo-07")["categoryId"])   # 키 없음
        self.assertIsNone(by_id(todos, "fixture-todo-08")["categoryId"])   # null
        self.assertEqual(by_id(todos, "fixture-todo-03")["categoryId"], tid("fixture-goal-a"))
        self.assertEqual(report["links"]["todosWithUnknownGoal"], 1)
        self.assertEqual(report["links"]["todosWithoutGoal"], 2)

    def test_recurring_setting_not_converted_to_routine(self):
        changes, report = self.convert()
        self.assertEqual(changes["routines"], [])
        self.assertEqual(changes["routineSkips"], [])
        self.assertTrue(all(t["routineId"] is None for t in changes["todos"]))
        # routineID가 있던 할 일은 일반 할 일로 옮기고 건수만 보고한다
        self.assertEqual(report["links"]["routineLinkedTodos"], 1)
        # 날짜 없는 반복 설정 문서는 건너뛴다
        self.assertEqual(report["skipped"]["todoWithoutDate"], 2)
        self.assertEqual(report["skipped"]["todoWithoutDateSampleIds"], ["fixture-nodate-02", "fixture-recurring-01"])
        self.assertNotIn(tid("fixture-recurring-01"), [t["id"] for t in changes["todos"]])
        self.assertEqual(report["output"]["routines"], 0)

    def test_unmapped_fields_reported(self):
        changes, report = self.convert()
        todo = report["unmappedFields"]["TodoItem"]
        goal = report["unmappedFields"]["Goal"]
        self.assertEqual(todo["dropped"]["remindAt"]["documents"], 2)
        self.assertEqual(todo["dropped"]["remindAt"]["nonNull"], 1)
        self.assertEqual(todo["dropped"]["routineID"]["documents"], 3)
        self.assertEqual(todo["dropped"]["routineID"]["nonNull"], 2)
        self.assertEqual(todo["dropped"]["routineID"]["inSkippedDocuments"], 1)
        self.assertEqual(todo["dropped"]["isMemoPublic"]["documents"], 1)
        # 매핑에 쓴 필드는 나오지 않는다
        for used in ("content", "date", "isDone", "completed", "doneTime", "createTime", "memo", "goalID"):
            self.assertNotIn(used, todo["dropped"])
            self.assertNotIn(used, todo["new"])
        # 문서에 없던 필드는 따로 보여 준다(값 종류 포함)
        self.assertEqual(sorted(todo["new"]), ["newThing", "repeatDays"])
        self.assertEqual(todo["new"]["newThing"], {"documents": 1, "nonNull": 1, "kinds": {"mapValue": 1}, "inSkippedDocuments": 0})
        self.assertEqual(todo["new"]["repeatDays"]["inSkippedDocuments"], 1)
        self.assertEqual(todo["new"]["repeatDays"]["kinds"], {"arrayValue": 1})
        self.assertEqual(goal["dropped"]["crewId"]["documents"], 1)
        self.assertEqual(goal["dropped"]["visibility"]["documents"], 1)
        self.assertEqual(goal["dropped"]["finishType"], {"documents": 3, "nonNull": 1, "kinds": {"nullValue": 2, "stringValue": 1}})
        self.assertEqual(goal["new"], {})
        # 미리 보기에도 이름이 보인다
        _, out, _, _ = self.cli(FIXTURES / "basic", expect=0)
        for name in ("remindAt", "newThing", "repeatDays", "crewId"):
            self.assertIn(name, out)

    def test_output_satisfies_contract_constraints(self):
        changes, report = self.convert("tricky")
        self.assertEqual(strict_problems(changes), [])
        self.assertEqual(transform.validate_changes(changes), [])
        cats, todos = changes["categories"], changes["todos"]

        # --- 카테고리
        c = by_id(cats, "fixture-tricky-goal-long")
        self.assertEqual((c["name"], units(c["name"])), ("가" * 50, 50))
        self.assertEqual(c["color"], "#A1B2C3")                      # 소문자 hex 문자열
        self.assertEqual(by_id(cats, "fixture-tricky-goal-empty")["name"], "(이름 없음)")
        self.assertEqual(by_id(cats, "fixture-tricky-goal-empty")["color"], "#F2C94C")   # 실수 -> 대체
        self.assertEqual(by_id(cats, "fixture-tricky-goal-nul")["name"], "AB")
        self.assertEqual(by_id(cats, "fixture-tricky-goal-nul")["color"], "#FFFFFF")
        pair = by_id(cats, "fixture-tricky-goal-pair")
        self.assertEqual(pair["name"], "x" * 49)                      # 이모지가 50 경계에 걸려 통째로 빠진다
        self.assertEqual(pair["color"], "#F2C94C")
        lone = by_id(cats, "fixture-tricky-goal-lone")
        self.assertEqual(lone["name"], "lone")
        self.assertEqual(lone["color"], "#345678")                    # 8자리는 AARRGGBB로 보고 하위 24비트

        # --- 할 일 제목
        def title(n):
            return by_id(todos, "fixture-tricky-%02d" % n)["title"]
        self.assertEqual(units(title(1)), 200)
        self.assertTrue(title(1).startswith("[fixture] ㄱㄱ"))
        for n in (2, 3, 8):
            self.assertEqual(title(n), "(제목 없음)", n)
        self.assertEqual(units(title(4)), 199)                         # 서로게이트 쌍이 200 경계에 걸림 -> 쌍 앞에서 자름
        self.assertFalse(title(4).endswith(EMOJI))
        self.assertEqual(units(title(5)), 200)                         # 쌍이 정확히 맞아 들어감
        self.assertTrue(title(5).endswith(EMOJI))
        self.assertEqual((title(6), title(7)), ("abc", "abc"))
        self.assertEqual(title(14), "[fixture] NBSP 양끝")
        self.assertEqual(title(15), "[fixture] 이모지 %s 와 한글" % (EMOJI * 3))

        # --- 메모
        def memo(n):
            return by_id(todos, "fixture-tricky-%02d" % n)["memo"]
        self.assertEqual(memo(9), "nul  lone")
        self.assertIsNone(memo(10))
        self.assertEqual(memo(11), "m" * 5000)                       # 메모는 길이를 자르지 않는다
        self.assertIsNone(memo(1))

        # --- 완료 불변식
        t12 = by_id(todos, "fixture-tricky-12")
        self.assertTrue(t12["isDone"])
        self.assertEqual(t12["doneAt"], t12["updatedAt"])
        t13 = by_id(todos, "fixture-tricky-13")
        self.assertFalse(t13["isDone"])
        self.assertIsNone(t13["doneAt"])

        # --- 다듬은 건수
        p = report["polished"]
        self.assertEqual(p["categoryNameTruncated"], 2)
        self.assertEqual(p["categoryNameEmptyReplaced"], 1)
        self.assertEqual(p["categoryColorFallback"], 2)
        self.assertEqual(p["categoryColorFromHexString"], 2)
        self.assertEqual(p["todoTitleTruncated"], 3)
        self.assertEqual(p["todoTitleEmptyReplaced"], 3)
        self.assertEqual(p["memoEmptyToNull"], 1)
        self.assertEqual(p["doneAtFilledFromUpdatedAt"], 1)
        self.assertEqual(p["doneTimeDroppedBecauseNotDone"], 1)
        self.assertEqual(p["removedNulChars"], 3)
        self.assertEqual(p["removedUnpairedSurrogates"], 6)

    def test_year_boundaries_are_accepted(self):
        def mutate(goals, todos):
            a = find_doc(todos, "fixture-todo-01")
            a["fields"]["date"] = {"integerValue": "-62135596800000"}          # 0001-01-01
            a["fields"].pop("createTime")
            a["createTime"] = "0001-01-01T00:00:00Z"
            a["updateTime"] = "0001-01-01T00:00:00.123456Z"
            b = find_doc(todos, "fixture-todo-02")
            b["fields"]["date"] = {"integerValue": "253402214400000"}          # 9999-12-31
            b["fields"].pop("createTime")
            b.pop("createTime")
            b.pop("updateTime")
        changes, _ = transform.convert(self.raw_variant(mutate=mutate))
        self.assertEqual(strict_problems(changes), [])
        t1 = by_id(changes["todos"], "fixture-todo-01")
        self.assertEqual((t1["date"], t1["createdAt"], t1["updatedAt"]), ("0001-01-01", "0001-01-01T00:00:00.000Z", "0001-01-01T00:00:00.123Z"))
        t2 = by_id(changes["todos"], "fixture-todo-02")
        self.assertEqual((t2["date"], t2["createdAt"]), ("9999-12-31", "9999-12-31T00:00:00.000Z"))

    def test_preview_summarises_the_conversion(self):
        _, out, _, _ = self.cli(FIXTURES / "basic", expect=0)
        for text in ("카테고리 5건", "할 일 8건", "2024-02-29 ~ 2025-12-02", "완료 3건", "미완료 5건",
                     "2024: 1건", "2025: 7건", "건너뜀", "스쿼트 50개", "다듬은 건수", "매핑하지 않은 필드", "처음 보는 필드"):
            self.assertIn(text, out)

    def test_outputs_are_private_to_the_owner(self):
        old = os.umask(0)                                   # 기본 권한이 넓게 나오도록 해서 우리가 좁히는지 본다
        self.addCleanup(os.umask, old)
        _, _, _, outdir = self.cli(FIXTURES / "basic", expect=0)
        self.assertEqual(stat.S_IMODE(outdir.stat().st_mode), 0o700)
        for name in ("changes.json", "report.json"):
            self.assertEqual(stat.S_IMODE((outdir / name).stat().st_mode), 0o600, name)
        self.assertEqual(sorted(p.name for p in outdir.iterdir()), ["changes.json", "report.json"])

    def test_cli_writes_changes_and_report(self):
        code, out, err, outdir = self.cli(FIXTURES / "basic", expect=0)
        changes = json.loads((outdir / "changes.json").read_text("utf-8"))
        self.assertEqual(sorted(changes), ["categories", "routineSkips", "routines", "todos"])
        report = json.loads((outdir / "report.json").read_text("utf-8"))
        self.assertEqual(report["output"]["todos"], 8)
        self.assertEqual(err, "")


class DeterminismTest(RawCase):
    def run_cli(self, out, hashseed):
        env = dict(os.environ, PYTHONHASHSEED=str(hashseed))
        r = subprocess.run([sys.executable, str(TOOL_DIR / "transform.py"), "--raw", str(FIXTURES / "tricky"), "--out", str(out)],
                           capture_output=True, env=env, check=False)
        self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace"))

    def test_transform_twice_is_byte_identical(self):
        a, b = self.tmp() / "a", self.tmp() / "b"
        self.run_cli(a, 1)
        self.run_cli(b, 2)
        for name in ("changes.json", "report.json"):
            self.assertEqual((a / name).read_bytes(), (b / name).read_bytes(), name)
        # 시계에서 온 값이 없다: 모든 시각이 원본에서 유도된다
        text = (a / "changes.json").read_text("utf-8")
        self.assertNotIn(str(datetime.date.today().year) + "-" + "%02d" % datetime.date.today().month + "-" + "%02d" % datetime.date.today().day + "T", text.replace("2025-12", "x"))


class AssumptionViolationTest(RawCase):
    def assert_stops(self, raw, expect_code, *needles):
        code, out, err, outdir = self.cli(raw)
        self.assertEqual(code, expect_code, err)
        self.assertFalse(outdir.exists(), "출력 폴더가 생겼다")
        for n in needles:
            self.assertIn(n, err)
        return err

    def test_date_not_utc_midnight_stops_without_output(self):
        def mutate(goals, todos):
            find_doc(todos, "fixture-todo-01")["fields"]["date"] = {"integerValue": str(1764547200000 + 3600000)}
        err = self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-01", "86400000", "1건")
        self.assertNotIn("fixture-todo-02", err)

    def test_date_with_non_integer_type_stops(self):
        def mutate(goals, todos):
            find_doc(todos, "fixture-todo-01")["fields"]["date"] = {"doubleValue": 1764547200000.0}
            find_doc(todos, "fixture-todo-02")["fields"]["date"] = {"stringValue": "2025-12-01"}
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-01", "fixture-todo-02", "2건")

    def test_date_missing_or_null_is_skipped_not_fatal(self):
        changes, report = self.convert()
        self.assertEqual(report["skipped"]["todoWithoutDate"], 2)   # 키 없음 1건 + null 1건

    def test_date_year_out_of_range_stops(self):
        def mutate(goals, todos):
            find_doc(todos, "fixture-todo-01")["fields"]["date"] = {"integerValue": "253402300800000"}   # 10000-01-01
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-01", "0001~9999")

    def test_missing_completion_field_stops(self):
        def mutate(goals, todos):
            find_doc(todos, "fixture-todo-01")["fields"].pop("isDone")
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-01", "isDone")

    def test_completion_fields_that_disagree_stop(self):
        def mutate(goals, todos):
            f = find_doc(todos, "fixture-todo-06")["fields"]
            f["isDone"] = {"booleanValue": True}
            f["completed"] = {"booleanValue": False}
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-06", "completed")

    def test_dateless_todo_without_completion_field_does_not_stop(self):
        # 반복 설정 문서 등 날짜 없는 문서는 어차피 옮기지 않으므로 완료 필드가 없어도 변환을 멈추지 않는다
        def mutate(goals, todos):
            find_doc(todos, "fixture-recurring-01")["fields"].pop("isDone")   # 키 없음
            find_doc(todos, "fixture-nodate-02")["fields"].pop("isDone")      # date가 null인 문서
        changes, report = transform.convert(self.raw_variant(mutate=mutate))
        self.assertEqual(report["skipped"]["todoWithoutDate"], 2)
        self.assertEqual(report["output"]["todos"], 8)
        ids = [t["id"] for t in changes["todos"]]
        self.assertNotIn(tid("fixture-recurring-01"), ids)
        self.assertNotIn(tid("fixture-nodate-02"), ids)
        self.assertEqual(changes["routines"], [])

    def test_dateless_todo_with_non_bool_completion_field_does_not_stop(self):
        def mutate(goals, todos):
            find_doc(todos, "fixture-recurring-01")["fields"]["isDone"] = {"stringValue": "no"}
            find_doc(todos, "fixture-nodate-02")["fields"]["completed"] = {"integerValue": "1"}
        changes, report = transform.convert(self.raw_variant(mutate=mutate))
        self.assertEqual(report["skipped"]["todoWithoutDate"], 2)
        self.assertEqual(report["output"]["todos"], 8)

    def test_dateless_todo_with_disagreeing_completion_fields_does_not_stop(self):
        def mutate(goals, todos):
            f = find_doc(todos, "fixture-recurring-01")["fields"]
            f["isDone"] = {"booleanValue": True}
            f["completed"] = {"booleanValue": False}
        _, report = transform.convert(self.raw_variant(mutate=mutate))
        self.assertEqual(report["skipped"]["todoWithoutDate"], 2)

    def test_completion_field_is_still_required_when_date_is_present(self):
        def mutate(goals, todos):
            find_doc(todos, "fixture-todo-01")["fields"]["isDone"] = {"stringValue": "true"}
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-01", "isDone")

    def test_completion_violation_is_reported_together_with_bad_date(self):
        # 날짜 값이 틀린 문서도 날짜가 있으니 완료 필드를 검사하고, 한 번에 모두 알린다
        def mutate(goals, todos):
            f = find_doc(todos, "fixture-todo-01")["fields"]
            f["date"] = {"integerValue": str(1764547200000 + 3600000)}
            f.pop("isDone")
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-01", "86400000", "isDone")

    def test_required_key_types_stop(self):
        def mutate(goals, todos):
            find_doc(todos, "fixture-todo-01")["fields"]["content"] = {"integerValue": "5"}
            find_doc(todos, "fixture-todo-02")["fields"].pop("content")
            find_doc(goals, "fixture-goal-a")["fields"]["title"] = {"nullValue": None}
        err = self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-01", "fixture-todo-02", "fixture-goal-a")
        self.assertIn("content", err)

    def test_optional_key_types_stop(self):
        def mutate(goals, todos):
            find_doc(todos, "fixture-todo-01")["fields"]["memo"] = {"integerValue": "1"}
            find_doc(todos, "fixture-todo-02")["fields"]["createTime"] = {"stringValue": "2025-12-01"}
            find_doc(todos, "fixture-todo-03")["fields"]["goalID"] = {"integerValue": "1"}
            find_doc(goals, "fixture-goal-a")["fields"]["priority"] = {"stringValue": "high"}
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-01", "fixture-todo-02", "fixture-todo-03", "fixture-goal-a")

    def test_duplicate_document_ids_stop(self):
        def mutate(goals, todos):
            todos.append(json.loads(json.dumps(find_doc(todos, "fixture-todo-01"))))
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-01", "중복")

    def test_goal_id_field_must_match_document_id(self):
        def mutate(goals, todos):
            find_doc(goals, "fixture-goal-a")["fields"]["id"] = {"stringValue": "someone-else"}
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-goal-a", "someone-else")

    def test_documents_of_another_owner_stop(self):
        def mutate(goals, todos):
            find_doc(todos, "fixture-todo-01")["fields"]["writerID"] = {"stringValue": "other-uid"}
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "fixture-todo-01", "other-uid")

    def test_malformed_document_stops(self):
        def mutate(goals, todos):
            todos.append({"fields": {}})
        self.assert_stops(self.raw_variant(mutate=mutate), 3, "name")

    def test_report_counts_all_violations_and_limits_samples(self):
        def mutate(goals, todos):
            for i in range(8):
                todos.append({"name": "projects/p/databases/(default)/documents/TodoItem/bad-%02d" % i,
                              "fields": {"content": {"stringValue": "x"}, "isDone": {"booleanValue": False},
                                         "date": {"integerValue": "1764547200001"}}})
        err = self.assert_stops(self.raw_variant(mutate=mutate), 3, "8건", "bad-00")
        self.assertNotIn("bad-07", err)     # 표본은 일부만

    def test_manifest_missing_stops(self):
        self.assert_stops(self.raw_variant(drop_manifest=True), 2, "manifest")

    def test_manifest_incomplete_stops(self):
        def man(m):
            m["complete"] = False
        self.assert_stops(self.raw_variant(manifest=man), 2, "complete")

    def test_manifest_complete_must_be_boolean_true(self):
        def man(m):
            m["complete"] = "true"
        self.assert_stops(self.raw_variant(manifest=man), 2, "complete")

    def test_manifest_count_mismatch_stops(self):
        def man(m):
            m["collections"]["TodoItem"] += 1
        self.assert_stops(self.raw_variant(manifest=man), 2, "TodoItem", "건수")

    def test_raw_file_missing_stops(self):
        raw = self.raw_variant()
        (raw / "Goal.json").unlink()
        self.assert_stops(raw, 2, "Goal.json")


class StaleResultTest(RawCase):
    """변환이 어떤 이유로든 실패하면 out 폴더의 이전 결과를 지운다(낡은 결과가 적재되지 않게)."""

    def good_run(self):
        _, _, _, outdir = self.cli(FIXTURES / "basic", expect=0)
        self.assertTrue((outdir / "changes.json").exists())
        self.assertTrue((outdir / "report.json").exists())
        (outdir / "notes.txt").write_text("남의 파일", "utf-8")     # 우리가 만든 파일이 아니면 건드리지 않는다
        return outdir

    def assert_results_gone(self, outdir):
        self.assertFalse((outdir / "changes.json").exists(), "changes.json이 남았다")
        self.assertFalse((outdir / "report.json").exists(), "report.json이 남았다")
        self.assertEqual(sorted(p.name for p in outdir.iterdir()), ["notes.txt"])    # .tmp 찌꺼기도 없다
        self.assertEqual((outdir / "notes.txt").read_text("utf-8"), "남의 파일")

    def test_assumption_violation_removes_previous_results(self):
        outdir = self.good_run()

        def mutate(goals, todos):
            find_doc(todos, "fixture-todo-01")["fields"].pop("isDone")
        code, _, err, _ = self.cli(self.raw_variant(mutate=mutate), out=outdir)
        self.assertEqual(code, 3)
        self.assertIn("fixture-todo-01", err)
        self.assertIn("지웠다", err)                 # 지웠다고 알린다
        self.assert_results_gone(outdir)

    def test_input_error_removes_previous_results(self):
        outdir = self.good_run()
        code, _, err, _ = self.cli(self.raw_variant(drop_manifest=True), out=outdir)
        self.assertEqual(code, 2)
        self.assertIn("지웠다", err)
        self.assert_results_gone(outdir)

    def test_contract_validation_failure_removes_previous_results(self):
        from unittest import mock
        outdir = self.good_run()
        with mock.patch.object(transform, "validate_changes", return_value=["todos[0].title: 비었다"]):
            code, _, err, _ = self.cli(FIXTURES / "basic", out=outdir)
        self.assertEqual(code, 4)
        self.assertIn("지웠다", err)
        self.assert_results_gone(outdir)

    def test_unexpected_exception_removes_previous_results(self):
        from unittest import mock
        outdir = self.good_run()
        with mock.patch.object(transform, "convert", side_effect=RuntimeError("버그")):
            with self.assertRaises(RuntimeError):
                self.cli(FIXTURES / "basic", out=outdir)
        self.assert_results_gone(outdir)

    def test_failure_without_previous_results_says_nothing_about_removal_and_creates_nothing(self):
        def mutate(goals, todos):
            find_doc(todos, "fixture-todo-01")["fields"].pop("isDone")
        code, _, err, outdir = self.cli(self.raw_variant(mutate=mutate))
        self.assertEqual(code, 3)
        self.assertNotIn("지웠다", err)
        self.assertFalse(outdir.exists())

    def test_write_failure_midway_leaves_no_half_written_results(self):
        from unittest import mock
        outdir = self.good_run()
        real_replace, calls = os.replace, []

        def flaky_replace(src, dst):
            calls.append(Path(dst).name)
            if len(calls) == 2:                      # 첫 파일은 옮겨졌고 두 번째에서 실패
                raise OSError("디스크가 가득 찼다")
            real_replace(src, dst)
        with mock.patch.object(os, "replace", flaky_replace):
            code, _, err, _ = self.cli(FIXTURES / "basic", out=outdir)
        self.assertEqual(len(calls), 2)
        self.assertEqual(code, 4)
        self.assertIn("쓰지 못했다", err)
        self.assert_results_gone(outdir)

    def test_success_replaces_previous_results_and_leaves_no_tmp_files(self):
        outdir = self.good_run()
        (outdir / "changes.json").write_text("낡은 내용", "utf-8")
        (outdir / "report.json.tmp").write_text("이전 실행이 죽으며 남긴 임시 파일", "utf-8")
        code, _, _, _ = self.cli(FIXTURES / "basic", out=outdir)
        self.assertEqual(code, 0)
        self.assertEqual(sorted(p.name for p in outdir.iterdir()), ["changes.json", "notes.txt", "report.json"])
        self.assertEqual(sorted(json.loads((outdir / "changes.json").read_text("utf-8"))),
                         ["categories", "routineSkips", "routines", "todos"])

    def test_results_are_written_through_temp_files_then_renamed(self):
        from unittest import mock
        real_replace, seen = os.replace, []

        def spy(src, dst):
            seen.append((Path(src).name, Path(dst).name, Path(src).exists()))
            real_replace(src, dst)
        with mock.patch.object(os, "replace", spy):
            self.cli(FIXTURES / "basic", expect=0)
        self.assertEqual(sorted((s, d) for s, d, _ in seen), [("changes.json.tmp", "changes.json"), ("report.json.tmp", "report.json")])
        self.assertTrue(all(existed for _, _, existed in seen))
        self.assertEqual(seen[-1][1], "changes.json")      # changes.json이 보이면 report.json은 이미 있다


class ValidateChangesTest(unittest.TestCase):
    def good(self):
        changes, _ = transform.convert(FIXTURES / "basic")
        return json.loads(json.dumps(changes))

    def test_validator_accepts_converted_output(self):
        self.assertEqual(transform.validate_changes(self.good()), [])

    def test_validator_rejects_what_the_server_rejects(self):
        def broken(mutator):
            c = self.good()
            mutator(c)
            self.assertNotEqual(transform.validate_changes(c), [])
        broken(lambda c: c["todos"][0].__setitem__("title", ""))
        broken(lambda c: c["todos"][0].__setitem__("title", "x" * 201))
        broken(lambda c: c["todos"][0].__setitem__("title", "a\u0000b"))
        broken(lambda c: c["todos"][0].__setitem__("title", "a\ud800"))
        broken(lambda c: c["todos"][0].__setitem__("memo", "a\u0000"))
        broken(lambda c: c["todos"][0].pop("memo"))                       # null이어도 키는 있어야 한다
        broken(lambda c: c["todos"][0].__setitem__("date", "0000-01-01"))
        broken(lambda c: c["todos"][0].__setitem__("date", "2025-02-30"))
        broken(lambda c: c["todos"][0].__setitem__("createdAt", "2025-12-01T00:00:00Z"))
        broken(lambda c: c["todos"][0].__setitem__("createdAt", "0000-12-01T00:00:00.000Z"))
        broken(lambda c: c["todos"][0].__setitem__("sortOrder", 2**31))
        broken(lambda c: c["todos"][0].__setitem__("sortOrder", True))
        broken(lambda c: c["todos"][0].__setitem__("isDone", "true"))
        broken(lambda c: c["todos"][0].__setitem__("id", c["todos"][0]["id"].upper()))
        broken(lambda c: c["todos"][0].__setitem__("categoryId", "not-a-uuid"))
        broken(lambda c: c["categories"][0].__setitem__("color", "#a1b2c3"))
        broken(lambda c: c["categories"][0].__setitem__("name", "가" * 51))
        broken(lambda c: c["categories"][0].__setitem__("name", ""))
        broken(lambda c: c.pop("routineSkips"))
        broken(lambda c: c["routines"].append({}))

        def done_without_time(c):
            t = next(t for t in c["todos"] if t["isDone"])
            t["doneAt"] = None
        broken(done_without_time)

        def time_while_not_done(c):
            t = next(t for t in c["todos"] if not t["isDone"])
            t["doneAt"] = t["updatedAt"]
        broken(time_while_not_done)

    def test_validator_rejects_duplicate_ids(self):
        c = self.good()
        c["todos"][1]["id"] = c["todos"][0]["id"]
        self.assertNotEqual(transform.validate_changes(c), [])

    def test_validator_counts_utf16_not_code_points(self):
        c = self.good()
        c["todos"][0]["title"] = EMOJI * 100          # 코드포인트 100개, UTF-16 200단위: 통과
        self.assertEqual(transform.validate_changes(c), [])
        c["todos"][0]["title"] = EMOJI * 101          # 202단위: 거절
        self.assertNotEqual(transform.validate_changes(c), [])


if __name__ == "__main__":
    unittest.main()
