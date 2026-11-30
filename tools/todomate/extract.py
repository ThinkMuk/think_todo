#!/usr/bin/env python3
"""todo mate(Firestore) 기록을 단 한 번 받아 raw/에 저장한다(일회성 이전의 1단계).

이전은 단 한 번이다. 이 스크립트는 Goal(목표)과 TodoItem(할 일)을 받아 raw/에 쓰고, transform.py가 그것을 변환하고,
load.py가 자기 서버에 넣는다. 주기 실행·증분 동기화·이어받기(커서 저장)·토큰 저장·갱신은 만들지 않았다.
중간에 멈추면 다시 실행해 처음부터 받는다. 표준 라이브러리만 쓰고 Python 3.9 이상에서 돈다.

사용법: python3 tools/todomate/extract.py [--raw DIR] [--force]

토큰: 브라우저에서 복사한 Firebase ID 토큰(JWT) 하나를 실행 중에 터미널에 붙여넣고 Enter. 인자·환경 변수·파일로 받지 않는다.
  getpass는 macOS에서 1024자 이상을 붙여넣으면 줄이 끝나지 않고 멈추므로 쓰지 않는다. /dev/tty를 비정규(non-canonical)
  모드·에코 끔으로 읽고, 끝나면 터미널 설정을 되돌린다. 토큰은 파일·로그·표준 출력·예외 메시지에 쓰지 않는다.
  서버가 돌려준 글에 토큰이 섞여 있으면 가려서 보인다. JWT 서명은 검증하지 않는다(서버가 한다).

요청: POST https://firestore.googleapis.com/v1/projects/mate-914f3/databases/(default)/documents:runQuery
  헤더는 Authorization(Bearer)과 Content-Type뿐이다. API 키와 App Check 헤더는 붙이지 않는다. 리다이렉트는 따라가지 않는다.
  먼저 Goal(userID == uid)을 limit 1로 한 번 불러 본다(탐침). 200이 아니거나 응답에 error가 있으면 거기서 멈춘다.
  본 추출은 Goal(userID)·TodoItem(writerID)을 각각 __name__ 오름차순 300건씩 받는다. 끝은 "이번 쪽 문서 수 < 300"이다.
  429·500·502·503·504·네트워크 오류는 요청 하나당 최대 6회 다시 시도한다(1초부터 1.5배, 최대 60초, 지터). 400·401·403·404는 즉시 멈춘다.
  응답 안의 error 원소는 다시 시도하지 않고 멈춘다. 문서 name이 겹치면 멈춘다.

저장: raw/Goal.json, raw/TodoItem.json은 응답의 document 객체를 고치지 않고 배열로 쓴다. 두 컬렉션이 모두 끝난 뒤에만
  임시 파일을 옮기고, 마지막에 raw/manifest.json을 쓴다. 중간에 실패하면 manifest와 최종 파일을 만들지 않고 임시 파일을 지운다.
  raw/manifest.json이 이미 있으면(한 번만 받는다) 토큰을 묻기 전에 멈춘다. --force를 주면 다시 받고, 다 받은 뒤에야 옛 덤프를 바꾼다.

종료 코드: 0 성공 / 2 입력 문제(토큰 형식·aud·iss·수명, manifest 존재, 터미널 없음) / 3 서버·네트워크 문제 /
4 토큰을 새로 받아야 함(401, 수명 부족) / 5 내부 오류 / 130 중단(Ctrl-C)
"""
import argparse
import base64
import datetime
import http.client
import json
import os
import random
import re
import subprocess
import sys
import termios
import time
import urllib.error
import urllib.request
from pathlib import Path

PROJECT_ID = "mate-914f3"
ISSUER = "https://securetoken.google.com/mate-914f3"
RUN_QUERY_URL = "https://firestore.googleapis.com/v1/projects/mate-914f3/databases/(default)/documents:runQuery"
COLLECTIONS = (("Goal", "userID"), ("TodoItem", "writerID"))   # (컬렉션, 소유자 필드)
PAGE_LIMIT = 300
PROBE_LIMIT = 1
MIN_START_LIFETIME = 600        # 초. 이보다 적게 남은 토큰으로는 시작하지 않는다
MIN_PAGE_LIFETIME = 120         # 초. 한 쪽을 받은 뒤 이보다 적게 남았고 요청이 더 남았으면 멈춘다
RETRY_STATUSES = frozenset({429, 500, 502, 503, 504})
MAX_RETRIES = 6                 # 요청 하나당 재시도 횟수(첫 시도는 별개)
BACKOFF_INITIAL = 1.0
BACKOFF_FACTOR = 1.5
BACKOFF_MAX = 60.0
BACKOFF_JITTER = 0.5            # 지연에 (1 ± 0.5)를 곱한다
REQUEST_TIMEOUT = 120
BODY_TEXT_LIMIT = 2000
PROMPT = "Firebase ID 토큰을 붙여넣고 Enter (화면에 표시되지 않는다): "
TOKEN_RENEW_HINT = "새 토큰으로 처음부터 다시 실행하라(이어받기는 없다)."
FORBIDDEN_HINT = "App Check 강제 또는 보안 규칙 거부일 수 있다. 이 스크립트로는 더 진행할 수 없으니 그대로 알려 달라."

EXIT_OK = 0
EXIT_INPUT = 2
EXIT_REMOTE = 3
EXIT_TOKEN = 4
EXIT_INTERNAL = 5
EXIT_INTERRUPTED = 130

JWT_RE = re.compile(r"[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+")
PASTE_MARKERS = ("\x1b[200~", "\x1b[201~")         # bracketed paste 시작·끝


class ExtractError(Exception):
    """사용자에게 그대로 보여 줄 수 있는 실패. 메시지에 토큰을 넣지 않는다."""

    def __init__(self, message, exit_code=EXIT_REMOTE):
        Exception.__init__(self, message)
        self.exit_code = exit_code


class InputProblem(ExtractError):
    def __init__(self, message):
        ExtractError.__init__(self, message, EXIT_INPUT)


class NetworkError(Exception):
    """전송 계층의 오류. 종류 이름만 담는다."""


# ------------------------------------------------------------------ 토큰

def read_secret(prompt, tty_path="/dev/tty"):
    """터미널에서 한 줄을 에코 없이, 길이 제한 없이 읽는다(붙여넣기 전용: 백스페이스 편집은 안 된다).

    설정을 바꾼 뒤에 프롬프트를 쓴다. 프롬프트가 보이면 이미 비정규 모드라서, 프롬프트를 보고 바로 붙여넣어도
    TCSAFLUSH에 버려지거나 줄 버퍼(macOS 1024자)에 잘리지 않는다."""
    try:
        fd = os.open(tty_path, os.O_RDWR | os.O_NOCTTY)
    except OSError:
        raise InputProblem("터미널(%s)을 열 수 없다. 터미널 앱에서 직접 실행하라(파이프·백그라운드 실행에서는 토큰을 받을 수 없다)." % tty_path)
    try:
        try:
            old = termios.tcgetattr(fd)
            new = termios.tcgetattr(fd)
        except termios.error:
            raise InputProblem("%s가 터미널이 아니다. 터미널 앱에서 직접 실행하라." % tty_path)
        new[3] &= ~(termios.ICANON | termios.ECHO)       # 줄 버퍼 끄기 + 에코 끄기
        new[6][termios.VMIN] = 1
        new[6][termios.VTIME] = 0
        termios.tcsetattr(fd, termios.TCSAFLUSH, new)
        try:
            os.write(fd, prompt.encode("utf-8"))
            buf = bytearray()
            while True:
                chunk = os.read(fd, 4096)
                if not chunk:
                    break
                cuts = [k for k in (chunk.find(b"\n"), chunk.find(b"\r")) if k >= 0]
                if cuts:
                    buf += chunk[:min(cuts)]
                    break
                buf += chunk
        finally:
            termios.tcsetattr(fd, termios.TCSAFLUSH, old)    # Ctrl-C여도 되돌린다
            try:
                os.write(fd, b"\n")
            except OSError:
                pass
        return buf.decode("ascii", "ignore")
    finally:
        os.close(fd)


def normalize_token(raw):
    """붙여넣은 글에서 bracketed paste 표식을 걷어 내고 JWT 형식(세 부분)인지 본다. 아니면 입력 내용 없이 거부한다."""
    text = raw
    for marker in PASTE_MARKERS:
        text = text.replace(marker, "")
    text = text.strip()
    if not JWT_RE.fullmatch(text):
        raise InputProblem("붙여넣은 값이 JWT 형식이 아니다(길이 %d). 점으로 나뉜 세 부분(영숫자·-·_)이어야 한다. "
                           "스니펫이 복사한 값만 붙여넣어라." % len(text))
    return text


def decode_payload(token):
    part = token.split(".")[1]
    try:
        payload = json.loads(base64.urlsafe_b64decode(part + "=" * (-len(part) % 4)).decode("utf-8"))
    except Exception:                                   # 하위 예외 메시지에 토큰 조각이 섞일 수 있어 붙이지 않는다
        raise InputProblem("토큰의 payload를 읽을 수 없다(JWT가 아니다). todo mate에서 받은 ID 토큰이 맞는지 확인하라.")
    if not isinstance(payload, dict):
        raise InputProblem("토큰의 payload가 JSON 객체가 아니다.")
    return payload


def check_claims(payload, now):
    """aud·iss·sub·exp를 검사하고 (uid, exp)를 돌려준다. 서명은 검증하지 않는다."""
    def show(value):
        return repr(value)[:80]

    if payload.get("aud") != PROJECT_ID:
        raise InputProblem("토큰의 aud가 %s가 아니다(받은 값: %s). todo mate에서 받은 토큰이 맞는지 확인하라."
                           % (PROJECT_ID, show(payload.get("aud"))))
    if payload.get("iss") != ISSUER:
        raise InputProblem("토큰의 iss가 %s가 아니다(받은 값: %s). todo mate에서 받은 토큰이 맞는지 확인하라."
                           % (ISSUER, show(payload.get("iss"))))
    sub = payload.get("sub")
    if not isinstance(sub, str) or not sub:
        raise InputProblem("토큰에 sub(uid)가 없다.")
    exp = payload.get("exp")
    if isinstance(exp, bool) or not isinstance(exp, (int, float)):
        raise InputProblem("토큰에 exp(만료 시각)가 없다.")
    remaining = exp - now
    if remaining < MIN_START_LIFETIME:
        raise ExtractError("토큰의 남은 수명이 %d초로 %d초 미만이다. 시작하지 않는다. 브라우저에서 토큰을 새로 받고 다시 실행하라."
                           % (max(int(remaining), 0), MIN_START_LIFETIME), EXIT_TOKEN)
    return sub, exp


# ------------------------------------------------------------------ 전송

class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None                                      # Authorization이 다른 주소로 가지 않게 3xx도 그대로 돌려준다


def urllib_transport(url, data, headers):
    """POST 하나를 보내고 (상태 코드, 본문 바이트)를 돌려준다. 네트워크 계층 오류는 NetworkError로 바꾼다."""
    request = urllib.request.Request(url, data=data, headers=headers, method="POST")
    opener = urllib.request.build_opener(_NoRedirect)
    try:
        with opener.open(request, timeout=REQUEST_TIMEOUT) as response:
            return response.status, response.read()
    except urllib.error.HTTPError as e:                  # URLError보다 먼저: HTTPError는 URLError(OSError)의 하위 클래스다
        try:
            return e.code, e.read()
        except (OSError, http.client.HTTPException):
            return e.code, b""
        finally:
            e.close()
    except (OSError, http.client.HTTPException) as e:    # URLError, 타임아웃, 연결 끊김. 3.9의 socket.timeout도 OSError다
        raise NetworkError(type(e).__name__)


def clear_clipboard():
    """macOS면 클립보드를 비운다. 비웠으면 True, 아니면(다른 OS·실패) False. 실패는 무시한다."""
    if sys.platform != "darwin":
        return False
    try:
        result = subprocess.run(["pbcopy"], input=b"", timeout=5, check=False,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return result.returncode == 0
    except Exception:
        return False


def backoff_delay(retry_index, rng):
    base = min(BACKOFF_MAX, BACKOFF_INITIAL * BACKOFF_FACTOR ** retry_index)
    return min(BACKOFF_MAX, base * rng.uniform(1 - BACKOFF_JITTER, 1 + BACKOFF_JITTER))


def build_query(collection, field, uid, limit, after_name=None):
    query = {
        "from": [{"collectionId": collection}],
        "where": {"fieldFilter": {"field": {"fieldPath": field}, "op": "EQUAL", "value": {"stringValue": uid}}},
        "orderBy": [{"field": {"fieldPath": "__name__"}, "direction": "ASCENDING"}],
        "limit": limit,
    }
    if after_name is not None:
        query["startAt"] = {"values": [{"referenceValue": after_name}], "before": False}   # before=false: 커서 문서를 제외한다
    return {"structuredQuery": query}


# ------------------------------------------------------------------ 실행 환경

class Env:
    """주입 가능한 바깥 세계: 전송, 시계, sleep, 난수, 토큰 입력, 클립보드, 출력."""

    def __init__(self, stdout, stderr, transport=None, clock=None, sleep=None, rng=None,
                 read_token=None, clear_clipboard_fn=None):
        self.out = stdout
        self.err = stderr
        self.transport = transport or urllib_transport
        self.clock = clock or time.time
        self.sleep = sleep or time.sleep
        self.rng = rng or random.Random()
        self.read_token = read_token or read_secret
        self.clear_clipboard = clear_clipboard_fn or clear_clipboard
        self.token = None                                # 읽은 뒤에만 채운다. 출력에서 가리는 데만 쓴다
        self.input_read = False                          # 토큰 입력이 돌아온 뒤에만 True. 그 전에는 클립보드를 건드리지 않는다
        self.clipboard_tried = False
        self.clipboard_cleared = False

    def say(self, text):
        print(text, file=self.out)
        if hasattr(self.out, "flush"):
            self.out.flush()

    def redact(self, text):
        if self.token:
            text = text.replace(self.token, "[토큰]")
        return text

    def release_clipboard(self):
        """토큰 입력을 받은 뒤라면 어떤 경로로 끝나든 클립보드를 한 번만 비운다. 실패해도 원래 오류를 가리지 않는다.

        비우지 못하면 clipboard_cleared가 False로 남아 main이 경고한다.
        """
        if not self.input_read or self.clipboard_tried:
            return
        self.clipboard_tried = True
        try:
            self.clipboard_cleared = bool(self.clear_clipboard())
        except Exception:
            self.clipboard_cleared = False
        if self.clipboard_cleared:
            self.say("클립보드를 비웠다.")

    def clip(self, text):
        text = self.redact(text).strip()
        if len(text) > BODY_TEXT_LIMIT:
            text = text[:BODY_TEXT_LIMIT] + "…(이하 생략)"
        return text or "(본문 없음)"


class Session:
    """토큰 하나로 runQuery를 보낸다. 재시도·오류 검사·수명 검사를 맡는다."""

    def __init__(self, env, token, uid, exp):
        self.env = env
        self.token = token
        self.uid = uid
        self.exp = exp

    def remaining(self):
        return self.exp - self.env.clock()

    def ensure_lifetime(self):
        remaining = self.remaining()
        if remaining < MIN_PAGE_LIFETIME:
            raise ExtractError("토큰의 남은 수명이 %d초로 %d초 미만이라 중단한다. %s"
                               % (max(int(remaining), 0), MIN_PAGE_LIFETIME, TOKEN_RENEW_HINT), EXIT_TOKEN)

    def query(self, collection, field, limit, after_name=None):
        """한 쪽을 받아 document 객체의 목록을 돌려준다."""
        env = self.env
        body = json.dumps(build_query(collection, field, self.uid, limit, after_name)).encode("utf-8")
        headers = {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"}
        retries = 0
        while True:
            last_body = b""
            try:
                status, raw = env.transport(RUN_QUERY_URL, body, headers)
            except NetworkError as e:
                reason = "네트워크 오류(%s)" % e
            else:
                if status == 200:
                    return self.documents(raw)
                if status not in RETRY_STATUSES:
                    raise self.http_failure(status, raw)
                reason = "HTTP %d" % status
                last_body = raw
            if retries >= MAX_RETRIES:
                text = "다시 시도 %d회를 모두 썼다. 마지막 사유: %s." % (MAX_RETRIES, reason)
                if last_body:
                    text += " 서버 응답: %s" % env.clip(last_body.decode("utf-8", "replace"))
                raise ExtractError(text + " 잠시 뒤 처음부터 다시 실행하라.", EXIT_REMOTE)
            delay = backoff_delay(retries, env.rng)
            retries += 1
            env.say("%s. %.1f초 뒤 다시 시도한다(%d/%d)." % (reason, delay, retries, MAX_RETRIES))
            env.sleep(delay)

    def http_failure(self, status, raw):
        lines = ["서버가 HTTP %d로 거절했다." % status,
                 "서버 응답: %s" % self.env.clip(raw.decode("utf-8", "replace"))]
        code = EXIT_REMOTE
        if status == 401:
            lines.append("토큰이 만료됐거나 무효다. " + TOKEN_RENEW_HINT)
            code = EXIT_TOKEN
        elif status == 403:
            lines.append(FORBIDDEN_HINT)
        return ExtractError("\n".join(lines), code)

    def documents(self, raw):
        """200 응답의 모든 원소에서 error를 확인하고, document가 있는 원소만 모아 돌려준다."""
        env = self.env
        try:
            data = json.loads(raw.decode("utf-8"))
        except (UnicodeDecodeError, ValueError):
            raise ExtractError("HTTP 200인데 응답이 JSON이 아니다(%d바이트)." % len(raw), EXIT_REMOTE)
        if not isinstance(data, list):
            raise ExtractError("HTTP 200인데 응답이 배열이 아니다. 서버 응답: %s"
                               % env.clip(json.dumps(data, ensure_ascii=False)), EXIT_REMOTE)
        docs = []
        for index, element in enumerate(data):
            if not isinstance(element, dict):
                raise ExtractError("응답 배열의 %d번째 원소가 객체가 아니다." % (index + 1), EXIT_REMOTE)
            if "error" in element:
                raise ExtractError("HTTP 200이지만 응답 배열의 %d번째 원소에 error가 있다. 서버 응답: %s"
                                   % (index + 1, env.clip(json.dumps(element["error"], ensure_ascii=False))), EXIT_REMOTE)
            if "document" in element:
                doc = element["document"]
                if not isinstance(doc, dict) or not isinstance(doc.get("name"), str) or not doc["name"]:
                    raise ExtractError("응답 배열의 %d번째 원소의 document에 name이 없다." % (index + 1), EXIT_REMOTE)
                docs.append(doc)
        return docs


# ------------------------------------------------------------------ 받기

def fetch_collection(session, collection, field, after_page):
    """컬렉션 하나를 끝까지 받는다. 끝은 "이번 쪽 문서 수 < PAGE_LIMIT"이다(done에 기대지 않는다)."""
    env = session.env
    docs = []
    seen = set()
    cursor = None
    page_no = 0
    while True:
        page_no += 1
        page = session.query(collection, field, PAGE_LIMIT, cursor)
        for doc in page:
            if doc["name"] in seen:
                raise ExtractError("%s %d쪽에서 이미 받은 문서 name이 또 왔다. 커서가 어긋났다. 중단한다."
                                   % (collection, page_no), EXIT_REMOTE)
            seen.add(doc["name"])
        docs.extend(page)
        finished = len(page) < PAGE_LIMIT
        env.say("%s %d쪽: %d건 (누적 %d건, 토큰 남은 수명 %d초)"
                % (collection, page_no, len(page), len(docs), max(int(session.remaining()), 0)))
        after_page(finished)
        if finished:
            return docs
        cursor = page[-1]["name"]


# ------------------------------------------------------------------ 저장

class RawStore:
    """임시 파일에 먼저 쓰고, 모두 끝난 뒤에만 옮긴다. manifest는 마지막에 쓴다."""

    def __init__(self, raw_dir):
        self.dir = Path(raw_dir)

    def final(self, name):
        return self.dir / name

    def tmp(self, name):
        return self.dir / (name + ".tmp")

    def write(self, name, data):
        self.dir.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd = os.open(str(self.tmp(name)), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=True, indent=2)      # 짝 없는 서리게이트(\ud800)도 이스케이프로 남아 UTF-8 인코딩에서 죽지 않는다
            f.write("\n")

    def names(self):
        return [c + ".json" for c, _ in COLLECTIONS] + ["manifest.json"]

    def discard(self):
        for name in self.names():
            try:
                self.tmp(name).unlink()
            except OSError:
                pass

    def commit(self, manifest):
        """옛 manifest 삭제 → 컬렉션 파일 이동 → 새 manifest 이동. 중간 상태가 complete로 보이지 않게 이 순서를 지킨다."""
        self.write("manifest.json", manifest)             # 쓰기 오류가 옛 덤프를 건드리기 전에 난다
        try:
            self.final("manifest.json").unlink()
        except FileNotFoundError:
            pass
        for collection, _ in COLLECTIONS:
            os.replace(str(self.tmp(collection + ".json")), str(self.final(collection + ".json")))
        os.replace(str(self.tmp("manifest.json")), str(self.final("manifest.json")))


def utc_iso(epoch):
    return datetime.datetime.fromtimestamp(epoch, tz=datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


# ------------------------------------------------------------------ 흐름

def run(args, env):
    raw_dir = Path(args.raw)
    if (raw_dir / "manifest.json").exists() and not args.force:
        raise InputProblem("%s가 이미 있다. todo mate 기록은 한 번만 받는 것이 원칙이라 덮어쓰지 않는다. "
                           "정말 다시 받으려면 --force를 붙여라. 토큰은 묻지 않았다." % (raw_dir / "manifest.json"))
    store = RawStore(raw_dir)
    env.say("todo mate 기록을 한 번 받아 %s에 저장한다. 토큰은 화면에 표시되지 않고 어디에도 저장되지 않는다." % raw_dir)
    try:
        pasted = env.read_token(PROMPT)
        env.input_read = True
        token = normalize_token(pasted)
        env.token = token
        uid, exp = check_claims(decode_payload(token), env.clock())
        session = Session(env, token, uid, exp)
        env.say("토큰 확인: 길이 %d, 남은 수명 %d초(약 %d분)." % (len(token), int(session.remaining()), int(session.remaining() // 60)))
        started = env.clock()

        env.say("탐침: Goal을 1건만 조회한다.")
        probe = session.query("Goal", "userID", PROBE_LIMIT)
        env.say("탐침 성공(HTTP 200, %d건)." % len(probe))
        if not probe:
            env.say("경고: 탐침에서 Goal이 0건이다. 웹과 앱의 계정이 다르거나 목표가 없는 계정일 수 있다. 계속한다.")

        counts = {}
        last_index = len(COLLECTIONS) - 1
        for index, (collection, field) in enumerate(COLLECTIONS):
            def after_page(finished, is_last=(index == last_index)):
                if not (finished and is_last):            # 요청이 더 남았을 때만 수명을 따진다. 다 받았으면 덤프를 버리지 않는다
                    session.ensure_lifetime()
            docs = fetch_collection(session, collection, field, after_page)
            counts[collection] = len(docs)
            store.write(collection + ".json", docs)

        manifest = {"complete": True, "collections": counts, "uid": uid, "extractedAt": utc_iso(env.clock())}
        store.commit(manifest)
        elapsed = env.clock() - started
        env.say("완료: Goal %d건, TodoItem %d건. 소요 %.1f초, 토큰 남은 수명 %d초."
                % (counts["Goal"], counts["TodoItem"], elapsed, max(int(session.remaining()), 0)))
        if counts["Goal"] == 0 and counts["TodoItem"] == 0:
            env.say("경고: 두 컬렉션 모두 0건이다. 계정이 맞는지 확인하라. 다시 받으려면 --force가 필요하다.")
        env.say("저장: %s (Goal.json, TodoItem.json, manifest.json)" % raw_dir)
        env.release_clipboard()
        env.say("다음: python3 tools/todomate/transform.py")
        return EXIT_OK
    finally:
        store.discard()
        env.release_clipboard()                           # 실패·중단 경로에서도 비운다(이미 비웠으면 아무것도 안 한다)


def main(argv=None, stdout=None, stderr=None, **deps):
    stdout = stdout or sys.stdout
    stderr = stderr or sys.stderr
    for stream in (stdout, stderr):
        if hasattr(stream, "reconfigure"):              # 로케일이 한글을 못 쓰는 터미널에서도 죽지 않게
            stream.reconfigure(errors="replace")
    parser = argparse.ArgumentParser(description="todo mate 기록을 단 한 번 받아 raw/에 저장한다(일회성 이전). 토큰은 실행 중에 입력한다.")
    parser.add_argument("--raw", default=str(Path(__file__).resolve().parent / "raw"),
                        help="덤프를 쓸 폴더 (기본 tools/todomate/raw)")
    parser.add_argument("--force", action="store_true", help="raw/manifest.json이 이미 있어도 다시 받는다")
    args = parser.parse_args(argv)
    env = Env(stdout, stderr, **deps)
    try:
        return run(args, env)
    except ExtractError as e:
        print(env.redact(str(e)), file=stderr)
        code = e.exit_code
    except KeyboardInterrupt:
        print("중단했다. 아무것도 저장하지 않았다(임시 파일은 지웠다).", file=stderr)
        code = EXIT_INTERRUPTED
    except Exception as e:                              # 예외 메시지에 토큰이 섞일 수 있어 종류와 위치만 보인다
        frame = e.__traceback__
        while frame is not None and frame.tb_next is not None:
            frame = frame.tb_next
        where = "%s:%d" % (Path(frame.tb_frame.f_code.co_filename).name, frame.tb_lineno) if frame else "?"
        print("내부 오류: %s (%s). 메시지는 토큰 보호를 위해 출력하지 않는다." % (type(e).__name__, where), file=stderr)
        code = EXIT_INTERNAL
    if env.input_read and not env.clipboard_cleared:
        print("클립보드에 토큰이 남아 있을 수 있다. 더 쓸 일이 없으면 비워라.", file=stderr)
    return code


if __name__ == "__main__":
    sys.exit(main())
