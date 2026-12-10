#!/bin/bash
# 아이폰에 앱을 다시 빌드해 설치한다. 무료 Apple 계정의 프로비저닝 프로파일은 발급 7일 뒤 만료되므로 그 전에 돌린다.
# 7일은 설치한 날이 아니라 프로파일이 발급된 날부터 센다. 프로파일이 아직 유효하면 Xcode는 그것을 다시 쓰고,
# 그러면 다시 설치해도 만료일이 그대로다. 그래서 설치할 때마다 쓰던 프로파일을 치워 두고 새로 받게 한다
# (2026-12-11 확인: 유효 기간이 남은 프로파일을 치우고 빌드하면 그 시각부터 7일짜리가 새로 발급된다).
#
# 쓰기 전에 한 번 해 둘 것:
#   - app/Config/Local.xcconfig에 내 팀을 적는다(Config/Signing.xcconfig에 예시가 있다).
#   - Xcode에 Apple 계정으로 로그인하고, 케이블로 연결해 Xcode에서 그 아이폰에 한 번 Run 한다(기기 등록과 페어링).
#
# 사용:
#   tools/ios-install/install.sh "<기기 이름>"
#   THINKTODO_DEVICE="<기기 이름>" tools/ios-install/install.sh
# 기기 이름은 `xcrun devicectl list devices`의 Name 열이다. UDID를 넣어도 된다. 저장소에는 적지 않는다.
#
# 덮어쓰는 설치라 앱의 데이터와 설정은 그대로 남는다.
set -euo pipefail

DEVICE="${1:-${THINKTODO_DEVICE:-}}"
if [ -z "$DEVICE" ]; then
  echo "기기 이름이 없다. 연결된 기기:" >&2
  xcrun devicectl list devices >&2 || true
  echo "사용: $0 \"<기기 이름>\"" >&2
  exit 2
fi

APP_DIR="$(cd "$(dirname "$0")/../../app" && pwd)"
DERIVED="${THINKTODO_DERIVED_DATA:-$HOME/Library/Caches/ThinkTodo-ios-install}"
PRODUCT="$DERIVED/Build/Products/Release-iphoneos/ThinkTodo.app"
LOG="$DERIVED/build.log"

if [ ! -f "$APP_DIR/Config/Local.xcconfig" ]; then
  echo "app/Config/Local.xcconfig가 없다. 팀 없이는 기기용으로 서명할 수 없다." >&2
  exit 3
fi

STATE_DIR="${THINKTODO_STATE_DIR:-$HOME/.local/share/thinktodo-ios-install}"
PROFILE_DIR="${THINKTODO_PROFILE_DIR:-$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles}"
# 만료까지 이만큼(초)보다 적게 남았으면 쓰던 프로파일을 치우고 새로 받는다. 기본은 7일이라 설치할 때마다 새로 받는다.
RENEW_MARGIN="${THINKTODO_RENEW_MARGIN:-604800}"
ASIDE="$DERIVED/profiles-aside"

# 프로파일 파일의 값 하나(ExpirationDate, UUID)를 읽는다.
profile_value() { security cms -D -i "$1" 2>/dev/null | plutil -extract "$2" raw - 2>/dev/null; }

# 빌드한 앱과 그 안의 확장에 든 프로파일 경로들.
embedded_profiles() { find "$PRODUCT" -name embedded.mobileprovision 2>/dev/null; }

# 든 프로파일 가운데 가장 이른 만료 시각(Unix 초). 못 읽으면 아무것도 찍지 않는다.
earliest_expiry() {
  local file stamp seconds earliest=""
  while IFS= read -r file; do
    stamp="$(profile_value "$file" ExpirationDate)" || continue
    seconds="$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$stamp" +%s 2>/dev/null)" || continue
    if [ -z "$earliest" ] || [ "$seconds" -lt "$earliest" ]; then earliest="$seconds"; fi
  done < <(embedded_profiles)
  if [ -n "$earliest" ]; then echo "$earliest"; fi
}

build() {
  # -allowProvisioningUpdates: 없거나 만료된 프로비저닝 프로파일을 Xcode에 로그인한 계정으로 새로 받는다.
  xcodebuild -project ThinkTodo.xcodeproj -scheme ThinkTodo -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$DERIVED" \
    -allowProvisioningUpdates build >"$LOG" 2>&1
}

cd "$APP_DIR"
mkdir -p "$DERIVED" "$STATE_DIR"
xcodegen generate >/dev/null

# 지난 빌드에 든 프로파일을(아직 유효해도) Xcode의 보관함에서 치워 둔다. 지우지 않고 옮긴다.
BEFORE="$(earliest_expiry)"
MOVED=0
if [ -n "$BEFORE" ] && [ "$((BEFORE - $(date +%s)))" -lt "$RENEW_MARGIN" ]; then
  # 지난번에 치워 둔 것은 한 단계 더 안으로 옮겨서, 빌드가 실패했을 때 이번에 치운 것만 돌려놓게 한다.
  mkdir -p "$ASIDE/old"
  for file in "$ASIDE"/*.mobileprovision; do
    if [ -f "$file" ]; then mv "$file" "$ASIDE/old/"; fi
  done
  while IFS= read -r file; do
    uuid="$(profile_value "$file" UUID)" || continue
    if [ -n "$uuid" ] && [ -f "$PROFILE_DIR/$uuid.mobileprovision" ]; then
      mv "$PROFILE_DIR/$uuid.mobileprovision" "$ASIDE/"
      MOVED=1
    fi
  done < <(embedded_profiles)
  if [ "$MOVED" = 1 ]; then echo "쓰던 프로파일을 치워 두고 새로 받는다."; fi
fi

echo "빌드 중 (기록: $LOG)"
if ! build; then
  # 새로 받지 못해 실패했을 수 있다. 치운 프로파일을 돌려놓고 한 번 더 빌드한다.
  if [ "$MOVED" = 1 ]; then
    echo "새 프로파일로 빌드하지 못했다. 쓰던 프로파일을 돌려놓고 다시 빌드한다."
    for file in "$ASIDE"/*.mobileprovision; do
      if [ -f "$file" ] && [ ! -f "$PROFILE_DIR/$(basename "$file")" ]; then mv "$file" "$PROFILE_DIR/"; fi
    done
    RETRY=1
  fi
  if [ "${RETRY:-0}" != 1 ] || ! build; then
    grep -E "error:|BUILD FAILED" "$LOG" | tail -20 >&2 || true
    echo "빌드 실패. 전체 기록: $LOG" >&2
    exit 4
  fi
fi

echo "설치 중: $DEVICE"
if ! xcrun devicectl device install app --device "$DEVICE" "$PRODUCT"; then
  echo "설치 실패. 아이폰이 같은 Wi-Fi에 있고 잠금이 풀려 있는지 본다." >&2
  exit 5
fi
# 설치한 앱에 든 프로파일의 만료 시각을 남긴다. schedule.sh의 예약이 이 값으로 언제 다시 설치할지 정한다.
touch "$STATE_DIR/last-success"
AFTER="$(earliest_expiry)"
if [ -z "$AFTER" ]; then
  rm -f "$STATE_DIR/expires-at"
  echo "설치 끝: $(date '+%Y-%m-%d %H:%M'). 만료 시각을 읽지 못했다(다음 예약 때 다시 설치한다)."
  exit 0
fi
echo "$AFTER" >"$STATE_DIR/expires-at"
echo "설치 끝: $(date '+%Y-%m-%d %H:%M'). 만료: $(date -r "$AFTER" '+%Y-%m-%d %H:%M')."
if [ -n "$BEFORE" ] && [ "$AFTER" -le "$BEFORE" ]; then
  echo "만료일이 늘지 않았다(새 프로파일을 받지 못했다). 예약이 만료 전에 다시 시도한다."
fi
