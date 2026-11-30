#!/usr/bin/env python3
"""todo mate 덤프(Firestore REST 문서)를 서버 push용 changes.json으로 바꾼다.

이전은 단 한 번이다. extract.py가 받아 둔 raw/ 덤프를 이 스크립트가 changes.json으로 바꾸고,
load.py가 자기 서버에 넣는다. 주기 실행·증분 동기화는 만들지 않는다. 같은 덤프를 다시 돌려도 결과 바이트가
같고(시각을 now()가 아닌 원본에서 유도한다), 다시 적재해도 서버가 전부 IGNORED로 답하는 것은 중간에 실패한 뒤
다시 돌리기 위한 안전장치다.

사용법: python3 tools/todomate/transform.py [--raw DIR] [--out DIR]
종료 코드: 0 성공 / 2 입력 문제(manifest 없음·미완성·건수 불일치, 파일 없음) / 3 가정 위반 / 4 내부 오류(계약 위반, 결과 파일 쓰기 실패).
실행을 시작하면 out 폴더의 이전 changes.json·report.json(과 임시 파일)부터 지운다. 변환이 어떤 이유로든 실패하면 새 결과는
쓰지 않으니 out 폴더에는 이번 덤프의 결과가 아닌 파일이 남지 않는다(낡은 결과를 적재하는 사고를 막는다).
성공하면 임시 파일에 쓴 뒤 이름을 바꿔서, 반쯤 쓴 파일이 남지 않는다.

================================ 가정 블록 ================================
docs/todomate-firestore.md의 필드 지식은 선례 코드에서 온 미검증 가정이다. 실제 덤프가 아래와 다르면 아무것도
쓰지 않고 무엇이 몇 건 어긋났는지(문서 id 표본 포함) 알린다. 표의 제목이 그대로 오류 메시지에 나온다.
"""
import argparse
import datetime
import json
import os
import re
import sys
from pathlib import Path

import uuid5

RULES = {
    "A1": "date: 정수(integerValue)이고 86400000(하루 ms)의 배수여야 한다(UTC 자정). date가 없거나 null인 문서는 '날짜 없는 할 일'로 건너뛴다",
    "A2": "date의 연도가 0001~9999 범위 밖이다",
    "B1": "isDone/completed: 날짜 있는 TodoItem에 bool이 하나 이상 있어야 하고 bool이 아닌 값이 있으면 안 된다(null은 없는 것으로 본다). 날짜 없는 문서는 검사하지 않는다",
    "B2": "isDone와 completed가 둘 다 있는데 값이 다르다(날짜 있는 TodoItem 대상)",
    "C1": "TodoItem.content: 문자열이어야 한다(날짜 없는 문서 포함 모든 TodoItem)",
    "C2": "Goal.title: 문자열이어야 한다(모든 Goal)",
    "C3": "선택 키의 타입: memo/goalID는 문자열 또는 null, createTime/doneTime은 정수(ms) 또는 null, Goal.priority는 유한한 숫자 또는 null (날짜 있는 할 일과 모든 Goal 대상)",
    "D1": "컬렉션 안에서 문서 id가 중복되었다",
    "E1": "createTime/doneTime 필드(ms)의 연도가 0001~9999 범위 밖이다",
    "E2": "문서 메타데이터 createTime/updateTime이 RFC3339 형식이 아니거나 연도가 0001~9999 범위 밖이다(날짜 있는 할 일과 모든 Goal 대상)",
    "F1": "필드 값이 Firestore REST 인코딩이 아니다(예: integerValue가 정수 문자열이 아님)",
    "G1": "문서 형식 오류: name(문서 경로)이 없거나 컬렉션 경로가 맞지 않거나 fields가 객체가 아니다",
    "H1": "id 필드(있으면)가 문서 id와 다르다",
    "H2": "소유자 필드(TodoItem.writerID, Goal.userID, 있으면)가 manifest의 uid와 다르다",
}
# 기타 가정(위반이 아니라 규칙): 완료 시각이 없으면 updatedAt을 쓰고, 미완료의 doneTime은 버린다.
# 날짜 없는 TodoItem(반복 설정 등)은 건너뛰고 건수만 보고한다. 루틴은 옮기지 않는다.
# ===========================================================================

DAY_MS = 86_400_000
MS_MIN = -62_135_596_800_000          # 0001-01-01T00:00:00.000Z
MS_MAX = 253_402_300_799_999          # 9999-12-31T23:59:59.999Z
DATE_MS_MAX = 253_402_214_400_000     # 9999-12-31 00:00 UTC
EPOCH = datetime.datetime(1970, 1, 1)

# 원본에 시각이 하나도 없는 카테고리에 쓰는 고정값. 앱에서 고치면 지금 시각이 이 값보다 항상 크다.
FALLBACK_TIMESTAMP = "2000-01-01T00:00:00.000Z"
DEFAULT_COLOR = "#F2C94C"
NAME_MAX = 50
TITLE_MAX = 200
EMPTY_NAME = "(이름 없음)"
EMPTY_TITLE = "(제목 없음)"
SAMPLE_LIMIT = 5

COLLECTIONS = ("Goal", "TodoItem")
CHANGE_KEYS = ("categories", "todos", "routines", "routineSkips")
COMMON_KEYS = ("id", "createdAt", "updatedAt", "deletedAt")
CATEGORY_KEYS = COMMON_KEYS + ("name", "color", "sortOrder")
TODO_KEYS = COMMON_KEYS + ("date", "title", "memo", "categoryId", "isDone", "doneAt", "sortOrder", "routineId")

# 매핑에 쓰는 필드 / 값을 검사만 하는 필드 / 알려졌지만 옮기지 않는 필드(그 밖의 필드는 '처음 보는 필드')
USED_FIELDS = {
    "Goal": {"title", "priority", "color"},
    "TodoItem": {"content", "date", "isDone", "completed", "doneTime", "createTime", "memo", "goalID"},
}
CHECKED_FIELDS = {"Goal": {"id", "userID"}, "TodoItem": {"id", "writerID"}}
DROPPED_FIELDS = {
    "Goal": {"finishType", "crewId", "visibility"},
    "TodoItem": {"routineID", "remindAt", "isMemoPublic", "likesTotalCount", "likes", "likesTotalSenderIDs",
                 "photoURL", "hasPhoto", "timer", "hasTimer", "spentTime"},
}

OTHER_ENCODINGS = {"timestampValue", "arrayValue", "mapValue", "bytesValue", "referenceValue", "geoPointValue"}

POLISHED_LABELS = (
    ("categoryNameTruncated", "카테고리 이름을 50단위로 자름"),
    ("categoryNameEmptyReplaced", "빈 카테고리 이름을 (이름 없음)으로 바꿈"),
    ("categoryColorFallback", "색을 변환하지 못해 기본색 #F2C94C로 바꿈"),
    ("categoryColorFromHexString", "문자열(#RRGGBB/#AARRGGBB) 색을 변환함"),
    ("todoTitleTruncated", "할 일 제목을 200단위로 자름"),
    ("todoTitleEmptyReplaced", "빈 제목을 (제목 없음)으로 바꿈"),
    ("memoEmptyToNull", "빈 메모를 null로 바꿈"),
    ("doneAtFilledFromUpdatedAt", "완료인데 완료 시각이 없어 updatedAt을 씀"),
    ("doneTimeDroppedBecauseNotDone", "미완료인데 있던 완료 시각을 버림"),
    ("removedNulChars", "제거한 NUL 문자"),
    ("removedUnpairedSurrogates", "제거한 짝 없는 서로게이트"),
)


class InputError(Exception):
    """manifest/파일 문제. 종료 코드 2."""


class AssumptionError(Exception):
    """덤프가 가정과 다르다. 종료 코드 3."""

    def __init__(self, violations):
        super().__init__("assumption violated")
        self.violations = violations


# ------------------------------------------------------------------ 문자열·시각 도구

def utf16_len(text):
    """UTF-16 코드 유닛 수. 짝 없는 서로게이트도 1로 센다(예외를 던지지 않는다)."""
    return sum(2 if ord(ch) > 0xFFFF else 1 for ch in text)


def truncate_utf16(text, limit):
    """UTF-16 limit 단위 이하로 자른다. 서로게이트 쌍은 통째로 남기거나 통째로 뺀다."""
    used = 0
    for index, ch in enumerate(text):
        width = 2 if ord(ch) > 0xFFFF else 1
        if used + width > limit:
            return text[:index]
        used += width
    return text


def clean_text(text):
    """NUL과 짝 없는 서로게이트를 뺀다. (정리한 문자열, 뺀 NUL 수, 뺀 서로게이트 수).

    이어 붙은 high+low 서로게이트 코드포인트는 짝이 맞으므로 실제 코드포인트 하나로 합쳐 남긴다.
    """
    out = []
    nul = lone = 0
    i, n = 0, len(text)
    while i < n:
        o = ord(text[i])
        if o == 0:
            nul += 1
        elif 0xD800 <= o <= 0xDBFF and i + 1 < n and 0xDC00 <= ord(text[i + 1]) <= 0xDFFF:
            out.append(chr(0x10000 + ((o - 0xD800) << 10) + (ord(text[i + 1]) - 0xDC00)))
            i += 1
        elif 0xD800 <= o <= 0xDFFF:
            lone += 1
        else:
            out.append(text[i])
        i += 1
    return "".join(out), nul, lone


def has_unpaired_surrogate(text):
    """서버(PushRequestParser)와 같은 규칙: high 뒤에 low가 오면 쌍, 그 밖의 서로게이트는 짝 없음."""
    i, n = 0, len(text)
    while i < n:
        o = ord(text[i])
        if 0xD800 <= o <= 0xDBFF and i + 1 < n and 0xDC00 <= ord(text[i + 1]) <= 0xDFFF:
            i += 1
        elif 0xD800 <= o <= 0xDFFF:
            return True
        i += 1
    return False


def format_ms(ms):
    """epoch ms -> YYYY-MM-DDTHH:MM:SS.mmmZ. 정수 연산만 쓴다(부동소수점·로케일 의존 없음)."""
    if not (MS_MIN <= ms <= MS_MAX):
        raise ValueError("연도가 0001~9999 범위 밖: %d" % ms)
    dt = EPOCH + datetime.timedelta(milliseconds=ms)
    return "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ" % (
        dt.year, dt.month, dt.day, dt.hour, dt.minute, dt.second, dt.microsecond // 1000)


def format_date_ms(ms):
    """UTC 자정 epoch ms -> YYYY-MM-DD."""
    if not (MS_MIN <= ms <= DATE_MS_MAX) or ms % DAY_MS != 0:
        raise ValueError("날짜로 바꿀 수 없는 값: %d" % ms)
    d = (EPOCH + datetime.timedelta(milliseconds=ms)).date()
    return "%04d-%02d-%02d" % (d.year, d.month, d.day)


_RFC3339 = re.compile(
    r"([0-9]{4})-([0-9]{2})-([0-9]{2})[Tt]([0-9]{2}):([0-9]{2}):([0-9]{2})(?:\.([0-9]{1,9}))?"
    r"(?:[Zz]|([+-])([0-9]{2}):([0-9]{2}))")


def parse_rfc3339_ms(text):
    """문서 메타데이터 시각(RFC3339, 소수 9자리까지) -> epoch ms. 밀리초 아래는 버린다. 형식·범위가 틀리면 ValueError."""
    m = _RFC3339.fullmatch(text) if isinstance(text, str) else None
    if not m:
        raise ValueError("RFC3339 형식이 아님")
    y, mo, d, h, mi, s = (int(m.group(i)) for i in range(1, 7))
    base = datetime.datetime(y, mo, d, h, mi, s)           # 잘못된 날짜·0000년·60초는 ValueError
    ms = (base - EPOCH) // datetime.timedelta(milliseconds=1)
    ms += int(((m.group(7) or "") + "000")[:3])
    if m.group(8):
        offset = int(m.group(9)) * 60 + int(m.group(10))
        ms -= (offset if m.group(8) == "+" else -offset) * 60_000
    if not (MS_MIN <= ms <= MS_MAX):
        raise ValueError("연도가 0001~9999 범위 밖")
    return ms


# ------------------------------------------------------------------ 가정 위반 모으기

class Violations:
    def __init__(self):
        self.groups = {}

    def add(self, code, label, detail=None):
        self.groups.setdefault(code, []).append((label, detail))

    def __bool__(self):
        return bool(self.groups)

    def render(self):
        lines = []
        for code in sorted(self.groups):
            entries = sorted(self.groups[code], key=lambda e: (e[0], e[1] or ""))
            samples = ", ".join(label + (" (%s)" % detail if detail else "") for label, detail in entries[:SAMPLE_LIMIT])
            more = "" if len(entries) <= SAMPLE_LIMIT else " 외 %d건" % (len(entries) - SAMPLE_LIMIT)
            lines.append("[%s] %s: %d건 (표본: %s%s)" % (code, RULES[code], len(entries), samples, more))
        return "\n".join(lines)


def shorten(value, limit=40):
    text = str(value)
    return text if len(text) <= limit else text[:limit] + "..."


# ------------------------------------------------------------------ 덤프 읽기

class Doc:
    __slots__ = ("coll", "id", "fields", "create_meta_raw", "update_meta_raw",
                 "create_meta", "update_meta", "date_ms", "is_done")

    def __init__(self, coll, doc_id, fields, create_meta_raw, update_meta_raw):
        self.coll = coll
        self.id = doc_id
        self.fields = fields
        self.create_meta_raw = create_meta_raw
        self.update_meta_raw = update_meta_raw
        self.create_meta = None
        self.update_meta = None
        self.date_ms = None
        self.is_done = None


def decode_value(raw):
    """Firestore 값 객체 -> (인코딩 이름, 값). 형식이 틀리면 None."""
    if not isinstance(raw, dict) or len(raw) != 1:
        return None
    (enc, value), = raw.items()
    if enc == "stringValue":
        return (enc, value) if isinstance(value, str) else None
    if enc == "integerValue":
        if isinstance(value, str) and re.fullmatch(r"-?[0-9]{1,30}", value):
            return enc, int(value)
        return None
    if enc == "doubleValue":
        if isinstance(value, bool):
            return None
        try:
            if isinstance(value, (int, float)) or value in ("NaN", "Infinity", "-Infinity"):
                return enc, float(value)
        except OverflowError:
            return None
        return None
    if enc == "booleanValue":
        return (enc, value) if isinstance(value, bool) else None
    if enc == "nullValue":
        return enc, None
    if enc in OTHER_ENCODINGS:
        return enc, value
    return None


def is_kind(field, enc):
    return field is not None and field[0] == enc


def is_present(field):
    return field is not None and field[0] != "nullValue"


def load_docs(coll, raw_docs, viol):
    docs, seen, dup_reported = [], set(), set()
    for index, raw in enumerate(raw_docs):
        label = "%s[%d]" % (coll, index)
        if not isinstance(raw, dict) or not isinstance(raw.get("name"), str):
            viol.add("G1", label, "name 없음")
            continue
        parts = raw["name"].split("/")
        doc_id = parts[-1]
        if not doc_id or len(parts) < 2 or parts[-2] != coll:
            viol.add("G1", shorten(raw["name"], 60), "컬렉션 경로가 %s이(가) 아님" % coll)
            continue
        try:
            doc_id.encode("utf-8")
        except UnicodeEncodeError:
            viol.add("G1", label, "문서 id에 짝 없는 서로게이트")
            continue
        raw_fields = raw.get("fields", {})
        if not isinstance(raw_fields, dict):
            viol.add("G1", doc_id, "fields가 객체가 아님")
            continue
        if doc_id in seen:
            if doc_id not in dup_reported:
                dup_reported.add(doc_id)
                viol.add("D1", doc_id)
            continue
        seen.add(doc_id)
        fields = {}
        for key in sorted(raw_fields):
            decoded = decode_value(raw_fields[key])
            if decoded is None:
                viol.add("F1", doc_id, key)
            else:
                fields[key] = decoded
        docs.append(Doc(coll, doc_id, fields, raw.get("createTime"), raw.get("updateTime")))
    return docs


def read_json(path):
    try:
        return json.loads(path.read_text("utf-8"))
    except FileNotFoundError:
        raise InputError("%s가 없다" % path.name)
    except (OSError, UnicodeDecodeError) as e:
        raise InputError("%s를 읽지 못했다: %s" % (path.name, type(e).__name__))
    except json.JSONDecodeError as e:
        raise InputError("%s가 올바른 JSON이 아니다(%d행 %d열)" % (path.name, e.lineno, e.colno))


def read_manifest_and_raw(raw_dir):
    """manifest 확인 후 두 컬렉션 파일을 읽는다. 부분 덤프가 조용히 변환되지 않게 건수까지 대조한다."""
    manifest = read_json(raw_dir / "manifest.json")
    if not isinstance(manifest, dict):
        raise InputError("manifest.json이 객체가 아니다")
    if manifest.get("complete") is not True:
        raise InputError("manifest.json의 complete가 true가 아니다. 덤프가 끝까지 받아지지 않았다. extract.py를 다시 돌려라")
    counts = manifest.get("collections")
    if not isinstance(counts, dict):
        raise InputError("manifest.json에 collections(컬렉션별 건수)가 없다")
    raw = {}
    for coll in COLLECTIONS:
        expected = counts.get(coll)
        if type(expected) is not int or expected < 0:
            raise InputError("manifest.json의 collections.%s 건수가 정수가 아니다" % coll)
        docs = read_json(raw_dir / (coll + ".json"))
        if not isinstance(docs, list):
            raise InputError("%s.json이 JSON 배열이 아니다" % coll)
        if len(docs) != expected:
            raise InputError("%s.json 건수(%d)가 manifest의 건수(%d)와 다르다. 덤프가 일부만 있거나 파일이 바뀌었다"
                             % (coll, len(docs), expected))
        raw[coll] = docs
    return manifest, raw


# ------------------------------------------------------------------ 가정 검사

def check_owner_and_id(doc, owner_key, uid, viol):
    f = doc.fields
    idf = f.get("id")
    if is_present(idf) and not (idf[0] == "stringValue" and idf[1] == doc.id):
        viol.add("H1", doc.id, shorten(idf[1] if idf[0] == "stringValue" else idf[0]))
    owner = f.get(owner_key)
    if uid is not None and is_present(owner) and not (owner[0] == "stringValue" and owner[1] == uid):
        viol.add("H2", doc.id, "%s: %s" % (owner_key, shorten(owner[1] if owner[0] == "stringValue" else owner[0])))


def check_meta(doc, viol):
    for attr, raw in (("create_meta", doc.create_meta_raw), ("update_meta", doc.update_meta_raw)):
        if raw is None:
            continue
        try:
            setattr(doc, attr, parse_rfc3339_ms(raw))
        except ValueError:
            viol.add("E2", doc.id, attr[:-5] + "Time")


def check_goal(doc, uid, viol):
    f = doc.fields
    if not is_kind(f.get("title"), "stringValue"):
        viol.add("C2", doc.id)
    p = f.get("priority")
    if p is not None and p[0] not in ("nullValue", "integerValue", "doubleValue"):
        viol.add("C3", doc.id, "priority")
    elif is_kind(p, "doubleValue") and p[1] != p[1] or is_kind(p, "doubleValue") and abs(p[1]) == float("inf"):
        viol.add("C3", doc.id, "priority")
    check_owner_and_id(doc, "userID", uid, viol)
    check_meta(doc, viol)


def check_todo(doc, uid, viol):
    f = doc.fields
    if not is_kind(f.get("content"), "stringValue"):
        viol.add("C1", doc.id)

    check_owner_and_id(doc, "writerID", uid, viol)

    # 날짜 (a)(e)
    date = f.get("date")
    if not is_present(date):
        return                                     # 날짜 없는 할 일: 건너뛴다. 아래 검사는 옮기는 문서만 대상으로 한다

    # 완료 필드 (b): 날짜가 있는 문서만. 날짜 값이 틀린 문서도 여기서 함께 검사해 위반을 한 번에 알린다
    values, bad = [], False
    for key in ("isDone", "completed"):
        field = f.get(key)
        if not is_present(field):
            continue
        if field[0] == "booleanValue":
            values.append(field[1])
        else:
            bad = True
    if bad or not values:
        viol.add("B1", doc.id)
    elif len(set(values)) > 1:
        viol.add("B2", doc.id)
    else:
        doc.is_done = values[0]

    if date[0] != "integerValue" or date[1] % DAY_MS != 0:
        viol.add("A1", doc.id, shorten(date[1]) if date[0] == "integerValue" else date[0])
        return
    if not (MS_MIN <= date[1] <= DATE_MS_MAX):
        viol.add("A2", doc.id)
        return
    doc.date_ms = date[1]

    # 옮기는 문서의 선택 키 (c)
    for key in ("memo", "goalID"):
        field = f.get(key)
        if field is not None and field[0] not in ("nullValue", "stringValue"):
            viol.add("C3", doc.id, key)
    for key in ("createTime", "doneTime"):
        field = f.get(key)
        if field is None or field[0] == "nullValue":
            continue
        if field[0] != "integerValue":
            viol.add("C3", doc.id, key)
        elif not (MS_MIN <= field[1] <= MS_MAX):
            viol.add("E1", doc.id, key)
    check_meta(doc, viol)


# ------------------------------------------------------------------ 변환

def new_polished():
    return {key: 0 for key, _ in POLISHED_LABELS}


def normalize_text(raw, limit, placeholder, polished, truncated_key, empty_key):
    text, nul, lone = clean_text(raw)
    polished["removedNulChars"] += nul
    polished["removedUnpairedSurrogates"] += lone
    text = text.strip()
    if not text:
        polished[empty_key] += 1
        return placeholder
    if utf16_len(text) > limit:
        text = truncate_utf16(text, limit).rstrip()       # 잘린 자리에 걸린 공백은 남기지 않는다
        if not text:                                      # 앞쪽이 전부 잘려 나가거나 공백뿐이면 빈 글과 같은 규칙
            polished[empty_key] += 1
            return placeholder
        polished[truncated_key] += 1
    return text


def convert_color(field, polished):
    if is_kind(field, "integerValue"):
        return "#%06X" % (field[1] & 0xFFFFFF)
    if is_kind(field, "stringValue"):
        m = re.fullmatch(r"#?([0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})", field[1].strip())
        if m:
            polished["categoryColorFromHexString"] += 1
            return "#" + m.group(1)[-6:].upper()       # 8자리는 AARRGGBB로 보고 알파를 버린다
    polished["categoryColorFallback"] += 1
    return DEFAULT_COLOR


def priority_of(doc):
    field = doc.fields.get("priority")
    return field[1] if field is not None and field[0] in ("integerValue", "doubleValue") else 0


def convert_memo(field, polished):
    if not is_kind(field, "stringValue"):
        return None
    text, nul, lone = clean_text(field[1])
    polished["removedNulChars"] += nul
    polished["removedUnpairedSurrogates"] += lone
    if text == "":
        polished["memoEmptyToNull"] += 1
        return None
    return text


def field_stats(docs, coll, skipped_ids):
    """매핑에 쓰지 않은 필드를 이름별로 센다. 버리는 필드(문서에 있던 것)와 처음 보는 필드를 나눈다."""
    ignore = USED_FIELDS[coll] | CHECKED_FIELDS[coll]
    dropped, new = {}, {}
    for doc in docs:
        for name, (enc, _) in doc.fields.items():
            if name in ignore:
                continue
            bucket = dropped if name in DROPPED_FIELDS[coll] else new
            stat = bucket.setdefault(name, {"documents": 0, "nonNull": 0, "kinds": {}})
            if coll == "TodoItem":
                stat.setdefault("inSkippedDocuments", 0)
                if doc.id in skipped_ids:
                    stat["inSkippedDocuments"] += 1
            stat["documents"] += 1
            if enc != "nullValue":
                stat["nonNull"] += 1
            stat["kinds"][enc] = stat["kinds"].get(enc, 0) + 1
    return {"dropped": dropped, "new": new}


def build(manifest, goal_docs, todo_docs):
    polished = new_polished()

    # --- 카테고리: priority 내림차순 순위(동률은 문서 id), priority 없으면 0
    categories = []
    ranked = sorted(goal_docs, key=lambda g: (-priority_of(g), g.id))
    for rank, g in enumerate(ranked):
        created = format_ms(g.create_meta) if g.create_meta is not None else FALLBACK_TIMESTAMP
        updated = format_ms(g.update_meta) if g.update_meta is not None else created
        categories.append({
            "id": uuid5.todomate_id(g.id),
            "createdAt": created,
            "updatedAt": updated,
            "deletedAt": None,
            "name": normalize_text(g.fields["title"][1], NAME_MAX, EMPTY_NAME, polished,
                                   "categoryNameTruncated", "categoryNameEmptyReplaced"),
            "color": convert_color(g.fields.get("color"), polished),
            "sortOrder": rank,
        })
    goal_ids = {g.id for g in goal_docs}
    terminated = sum(1 for g in goal_docs if is_present(g.fields.get("finishType")))

    # --- 할 일
    dated = [t for t in todo_docs if t.date_ms is not None]
    skipped = sorted(t.id for t in todo_docs if t.date_ms is None)
    created_ms = {}
    for t in dated:
        field = t.fields.get("createTime")
        if is_kind(field, "integerValue"):
            created_ms[t.id] = field[1]
        elif t.create_meta is not None:
            created_ms[t.id] = t.create_meta
        else:
            created_ms[t.id] = t.date_ms
    by_date = {}
    for t in dated:
        by_date.setdefault(t.date_ms, []).append(t)

    todos = []
    unknown_goal = without_goal = routine_linked = 0
    for date_ms in sorted(by_date):
        group = sorted(by_date[date_ms], key=lambda t: (created_ms[t.id], t.id))
        date_text = format_date_ms(date_ms)
        for order, t in enumerate(group):
            f = t.fields
            created = format_ms(created_ms[t.id])
            updated_ms = t.update_meta if t.update_meta is not None else created_ms[t.id]
            updated = format_ms(updated_ms)
            done_time = f.get("doneTime")
            if t.is_done:
                if is_kind(done_time, "integerValue"):
                    done_at = format_ms(done_time[1])
                else:
                    done_at = updated
                    polished["doneAtFilledFromUpdatedAt"] += 1
            else:
                done_at = None
                if is_kind(done_time, "integerValue"):
                    polished["doneTimeDroppedBecauseNotDone"] += 1
            goal = f.get("goalID")
            category_id = None
            if is_kind(goal, "stringValue") and goal[1] != "":
                if goal[1] in goal_ids:
                    category_id = uuid5.todomate_id(goal[1])
                else:
                    unknown_goal += 1
            else:
                without_goal += 1
            routine = f.get("routineID")
            if is_present(routine) and not (routine[0] == "stringValue" and routine[1] == ""):
                routine_linked += 1
            todos.append({
                "id": uuid5.todomate_id(t.id),
                "createdAt": created,
                "updatedAt": updated,
                "deletedAt": None,
                "date": date_text,
                "title": normalize_text(f["content"][1], TITLE_MAX, EMPTY_TITLE, polished,
                                        "todoTitleTruncated", "todoTitleEmptyReplaced"),
                "memo": convert_memo(f.get("memo"), polished),
                "categoryId": category_id,
                "isDone": t.is_done,
                "doneAt": done_at,
                "sortOrder": order,
                "routineId": None,
            })

    changes = {"categories": categories, "todos": todos, "routines": [], "routineSkips": []}

    per_year = {}
    for todo in todos:
        per_year[todo["date"][:4]] = per_year.get(todo["date"][:4], 0) + 1
    done_count = sum(1 for todo in todos if todo["isDone"])
    skipped_set = set(skipped)
    report = {
        "source": {
            "extractedAt": manifest.get("extractedAt"),
            "documents": {"Goal": len(goal_docs), "TodoItem": len(todo_docs)},
        },
        "output": {
            "categories": len(categories),
            "todos": len(todos),
            "routines": 0,
            "routineSkips": 0,
            "done": done_count,
            "notDone": len(todos) - done_count,
            "dateMin": todos[0]["date"] if todos else None,
            "dateMax": todos[-1]["date"] if todos else None,
            "perYear": per_year,
        },
        "skipped": {
            "todoWithoutDate": len(skipped),
            "todoWithoutDateSampleIds": skipped[:SAMPLE_LIMIT],
        },
        "links": {
            "terminatedGoals": terminated,
            "todosWithUnknownGoal": unknown_goal,
            "todosWithoutGoal": without_goal,
            "routineLinkedTodos": routine_linked,
        },
        "polished": polished,
        "unmappedFields": {
            "Goal": field_stats(goal_docs, "Goal", set()),
            "TodoItem": field_stats(todo_docs, "TodoItem", skipped_set),
        },
    }
    return changes, report


def convert(raw_dir):
    """덤프 폴더를 읽어 (changes, report)를 만든다. 입력·가정 문제는 InputError/AssumptionError."""
    raw_dir = Path(raw_dir)
    manifest, raw = read_manifest_and_raw(raw_dir)
    uid = manifest.get("uid") if isinstance(manifest.get("uid"), str) else None
    viol = Violations()
    goal_docs = load_docs("Goal", raw["Goal"], viol)
    todo_docs = load_docs("TodoItem", raw["TodoItem"], viol)
    for g in goal_docs:
        check_goal(g, uid, viol)
    for t in todo_docs:
        check_todo(t, uid, viol)
    if viol:
        raise AssumptionError(viol)
    return build(manifest, goal_docs, todo_docs)


# ------------------------------------------------------------------ 계약 검증 (load.py도 쓴다)

_ID = re.compile(r"[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}")
_TIMESTAMP = re.compile(r"([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})\.[0-9]{3}Z")
_DATE = re.compile(r"([0-9]{4})-([0-9]{2})-([0-9]{2})")
_COLOR = re.compile(r"#[0-9A-F]{6}")


def _bad_id(value):
    return not (isinstance(value, str) and _ID.fullmatch(value))


def _bad_timestamp(value):
    m = _TIMESTAMP.fullmatch(value) if isinstance(value, str) else None
    if not m:
        return True
    try:
        datetime.datetime(*(int(g) for g in m.groups()))      # 없는 날짜·24시·60초·0000년을 거른다
    except ValueError:
        return True
    return False


def _bad_date(value):
    m = _DATE.fullmatch(value) if isinstance(value, str) else None
    if not m:
        return True
    try:
        datetime.date(*(int(g) for g in m.groups()))
    except ValueError:
        return True
    return False


def _text_problem(value, low, high):
    if not isinstance(value, str):
        return "문자열이 아님"
    if "\x00" in value:
        return "NUL 포함"
    if has_unpaired_surrogate(value):
        return "짝 없는 서로게이트 포함"
    n = utf16_len(value)
    if n < low or n > high:
        return "UTF-16 길이 %d이(가) %d..%d 밖" % (n, low, high)
    return None


def _bad_int32(value):
    return type(value) is not int or not (-2**31 <= value <= 2**31 - 1)


def validate_changes(changes):
    """계약 1~2장과 서버 PushRequestParser가 요구하는 형식을 검사한다. 문제 설명 목록(없으면 빈 리스트)."""
    problems = []
    if not isinstance(changes, dict) or set(changes) != set(CHANGE_KEYS):
        return ["최상위 키가 %s이(가) 아님" % (list(CHANGE_KEYS),)]
    for key in ("routines", "routineSkips"):
        if changes[key] != []:
            problems.append("%s: 이 이전은 루틴·루틴 건너뜀을 만들지 않는다(빈 배열이어야 함)" % key)
    for kind, keys in (("categories", CATEGORY_KEYS), ("todos", TODO_KEYS)):
        records = changes[kind]
        if not isinstance(records, list):
            problems.append("%s: 배열이 아님" % kind)
            continue
        seen = set()
        for i, r in enumerate(records):
            where = "%s[%d]" % (kind, i)
            if not isinstance(r, dict):
                problems.append("%s: 객체가 아님" % where)
                continue
            missing, extra = [k for k in keys if k not in r], [k for k in r if k not in keys]
            if missing or extra:
                problems.append("%s: 키가 맞지 않음(없음 %s, 모르는 키 %s)" % (where, missing, extra))
                continue
            if _bad_id(r["id"]):
                problems.append("%s.id: 소문자 UUID가 아님" % where)
            elif r["id"] in seen:
                problems.append("%s.id: 중복(%s)" % (where, r["id"]))
            else:
                seen.add(r["id"])
            for key in ("createdAt", "updatedAt"):
                if _bad_timestamp(r[key]):
                    problems.append("%s.%s: 시각 형식이 아님" % (where, key))
            if r["deletedAt"] is not None and _bad_timestamp(r["deletedAt"]):
                problems.append("%s.deletedAt: 시각 형식이 아님" % where)
            if _bad_int32(r["sortOrder"]):
                problems.append("%s.sortOrder: 32비트 정수가 아님" % where)
            if kind == "categories":
                _check_category(r, where, problems)
            else:
                _check_todo_record(r, where, problems)
    return problems


def _check_category(r, where, problems):
    problem = _text_problem(r["name"], 1, NAME_MAX)
    if problem:
        problems.append("%s.name: %s" % (where, problem))
    if not (isinstance(r["color"], str) and _COLOR.fullmatch(r["color"])):
        problems.append("%s.color: #RRGGBB 대문자가 아님" % where)


def _check_todo_record(r, where, problems):
    if _bad_date(r["date"]):
        problems.append("%s.date: 달력 날짜 형식이 아님" % where)
    problem = _text_problem(r["title"], 1, TITLE_MAX)
    if problem:
        problems.append("%s.title: %s" % (where, problem))
    if r["memo"] is not None:
        problem = _text_problem(r["memo"], 0, 10**9)
        if problem:
            problems.append("%s.memo: %s" % (where, problem))
    for key in ("categoryId", "routineId"):
        if r[key] is not None and _bad_id(r[key]):
            problems.append("%s.%s: 소문자 UUID가 아님" % (where, key))
    if type(r["isDone"]) is not bool:
        problems.append("%s.isDone: bool이 아님" % where)
    elif r["isDone"] != (r["doneAt"] is not None):
        problems.append("%s: isDone과 doneAt이 맞지 않음(isDone이면 doneAt이 있고 아니면 null)" % where)
    if r["doneAt"] is not None and _bad_timestamp(r["doneAt"]):
        problems.append("%s.doneAt: 시각 형식이 아님" % where)


# ------------------------------------------------------------------ 출력

RESULT_NAMES = ("changes.json", "report.json")


def clear_results(out_dir):
    """out 폴더의 changes.json·report.json과 그 임시 파일(.tmp)을 지우고, 지운 파일 이름과 못 지운 파일 이름을 돌려준다.
    폴더나 파일이 원래 없으면 아무것도 하지 않는다(폴더를 만들지 않는다). 우리가 만드는 이름만 지운다."""
    removed, failed = [], []
    for name in RESULT_NAMES:
        for candidate in (name, name + ".tmp"):
            try:
                (out_dir / candidate).unlink()
            except (FileNotFoundError, NotADirectoryError):
                continue
            except OSError:
                failed.append(candidate)
            else:
                removed.append(candidate)
    return removed, failed


def write_outputs(out_dir, changes, report):
    """임시 파일에 다 쓴 뒤 이름을 바꾼다. 도중에 실패하면(Ctrl+C 포함) 쓰던 파일을 모두 지우고 예외를 다시 던진다.
    changes.json을 마지막에 바꾸므로, changes.json이 보이면 report.json은 이미 있다."""
    out_dir.mkdir(mode=0o700, parents=True, exist_ok=True)      # raw/와 같게 본인만 읽는다
    payloads = (
        ("report.json", json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True)),
        ("changes.json", json.dumps(changes, ensure_ascii=False, indent=2)),
    )
    try:
        for name, text in payloads:
            fd = os.open(str(out_dir / (name + ".tmp")), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "wb") as f:
                f.write((text + "\n").encode("utf-8"))
        for name, _ in payloads:
            os.replace(out_dir / (name + ".tmp"), out_dir / name)
    except BaseException:
        clear_results(out_dir)
        raise


def _format_stats(bucket):
    if not bucket:
        return "없음"
    parts = []
    for name in sorted(bucket):
        s = bucket[name]
        kinds = ", ".join("%s %d" % (k, s["kinds"][k]) for k in sorted(s["kinds"]))
        extra = ", 날짜 없는 문서 %d건 안에" % s["inSkippedDocuments"] if s.get("inSkippedDocuments") else ""
        parts.append("%s (%d건, null 아님 %d건, 값 종류 %s%s)" % (name, s["documents"], s["nonNull"], kinds, extra))
    return "; ".join(parts)


def render_preview(changes, report):
    out, links, skipped = report["output"], report["links"], report["skipped"]
    names = {c["id"]: c["name"] for c in changes["categories"]}
    lines = [
        "=== todo mate 변환 미리 보기 ===",
        "원본: Goal %d건, TodoItem %d건 (추출 시각 %s)" % (
            report["source"]["documents"]["Goal"], report["source"]["documents"]["TodoItem"],
            report["source"]["extractedAt"]),
        "결과: 카테고리 %d건, 할 일 %d건 (루틴·루틴 건너뜀은 만들지 않음)" % (out["categories"], out["todos"]),
        "날짜 범위: %s" % ("%s ~ %s" % (out["dateMin"], out["dateMax"]) if out["todos"] else "-"),
        "완료 %d건, 미완료 %d건" % (out["done"], out["notDone"]),
        "연도별 할 일:",
    ]
    lines += ["  %s: %d건" % (year, out["perYear"][year]) for year in sorted(out["perYear"])]
    lines.append("건너뜀: 날짜 없는 할 일 %d건%s" % (
        skipped["todoWithoutDate"],
        " (표본: %s)" % ", ".join(skipped["todoWithoutDateSampleIds"]) if skipped["todoWithoutDate"] else ""))
    lines += [
        "연결: 종료 표시된 목표 %d건은 일반 카테고리로 옮김 / 목록에 없는 목표를 가리키던 할 일 %d건과 목표 없는 할 일 %d건은 카테고리 없음"
        % (links["terminatedGoals"], links["todosWithUnknownGoal"], links["todosWithoutGoal"]),
        "      루틴에 묶여 있던 할 일 %d건은 일반 할 일로 옮김(루틴 연결은 버림)" % links["routineLinkedTodos"],
    ]
    dates = sorted({t["date"] for t in changes["todos"]})
    if dates:
        lines.append("표본(첫 날짜 / 가운데 날짜 / 마지막 날짜, 날짜마다 최대 3건):")
        for date in sorted({dates[0], dates[len(dates) // 2], dates[-1]}):
            day = [t for t in changes["todos"] if t["date"] == date]
            lines.append("  %s (%d건)" % (date, len(day)))
            for t in day[:3]:
                lines.append("    - [%s] %s %s" % (shorten(names.get(t["categoryId"], "카테고리 없음"), 20),
                                                   shorten(t["title"], 40),
                                                   "(완료)" if t["isDone"] else "(미완료)"))
    lines.append("다듬은 건수:")
    lines += ["  %s: %d" % (label, report["polished"][key]) for key, label in POLISHED_LABELS]
    unmapped = report["unmappedFields"]
    lines.append("매핑하지 않은 필드:")
    lines.append("  버리는 필드(문서에 있던 것):")
    for coll in COLLECTIONS:
        lines.append("    %s: %s" % (coll, _format_stats(unmapped[coll]["dropped"])))
    lines.append("  처음 보는 필드(문서에 없던 것):")
    for coll in COLLECTIONS:
        lines.append("    %s: %s" % (coll, _format_stats(unmapped[coll]["new"])))
    return "\n".join(lines)


def main(argv=None, stdout=None, stderr=None):
    stdout = stdout or sys.stdout
    stderr = stderr or sys.stderr
    for stream in (stdout, stderr):
        if hasattr(stream, "reconfigure"):             # 로케일이 한글을 못 쓰는 터미널에서도 죽지 않게
            stream.reconfigure(errors="replace")
    here = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description="todo mate 덤프를 서버 push용 changes.json으로 변환한다(일회성 이전).")
    parser.add_argument("--raw", default=str(here / "raw"), help="extract.py가 만든 덤프 폴더 (기본 tools/todomate/raw)")
    parser.add_argument("--out", default=str(here / "out"), help="changes.json, report.json을 쓸 폴더 (기본 tools/todomate/out)")
    args = parser.parse_args(argv)
    out_dir = Path(args.out)

    # 시작하자마자 이전 결과를 지운다: 이후 어떤 이유로(예상 못 한 예외 포함) 실패해도 낡은 결과가 out 폴더에 남지 않는다.
    removed, failed = clear_results(out_dir)

    def stale_note():
        if removed:
            print("이전 실행의 결과(%s)를 지웠다. 이번 실행은 실패했으니 적재할 결과가 없다." % ", ".join(removed), file=stderr)
        if failed:
            print("경고: %s을(를) 지우지 못했다. 이번 덤프의 결과가 아니니 적재하지 마라(직접 지워라)." % ", ".join(failed), file=stderr)

    try:
        changes, report = convert(args.raw)
    except InputError as e:
        print("입력 오류: %s" % e, file=stderr)
        print("아무것도 쓰지 않았다.", file=stderr)
        stale_note()
        return 2
    except AssumptionError as e:
        print("가정 위반: 덤프가 todo mate 필드 가정과 다르다. 아무것도 쓰지 않았다.", file=stderr)
        print(e.violations.render(), file=stderr)
        print("가정이 틀렸다면 transform.py 맨 위 가정 블록과 변환 규칙을 고친 뒤 다시 돌려라.", file=stderr)
        stale_note()
        return 3
    problems = validate_changes(changes)
    if problems:
        print("내부 오류: 변환 결과가 계약을 어겼다(%d건). 아무것도 쓰지 않았다." % len(problems), file=stderr)
        for p in problems[:10]:
            print("  " + p, file=stderr)
        stale_note()
        return 4
    try:
        write_outputs(out_dir, changes, report)
    except OSError as e:
        print("내부 오류: 결과 파일을 쓰지 못했다(%s). 쓰던 파일은 지웠다." % e, file=stderr)
        stale_note()
        return 4
    print(render_preview(changes, report), file=stdout)
    print("쓴 파일: %s, %s" % (out_dir / "changes.json", out_dir / "report.json"), file=stdout)
    return 0


if __name__ == "__main__":
    sys.exit(main())
