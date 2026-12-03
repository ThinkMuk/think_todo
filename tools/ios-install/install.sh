#!/bin/bash
# 아이폰에 앱을 다시 빌드해 설치한다. 무료 Apple 계정은 설치한 앱이 7일 뒤 만료되므로 그 전에 돌린다.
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

cd "$APP_DIR"
mkdir -p "$DERIVED"
xcodegen generate >/dev/null

# -allowProvisioningUpdates: 만료된 프로비저닝 프로파일을 Xcode에 로그인한 계정으로 새로 받는다.
echo "빌드 중 (기록: $LOG)"
if ! xcodebuild -project ThinkTodo.xcodeproj -scheme ThinkTodo -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$DERIVED" \
  -allowProvisioningUpdates build >"$LOG" 2>&1; then
  grep -E "error:|BUILD FAILED" "$LOG" | tail -20 >&2 || true
  echo "빌드 실패. 전체 기록: $LOG" >&2
  exit 4
fi

echo "설치 중: $DEVICE"
if ! xcrun devicectl device install app --device "$DEVICE" "$PRODUCT"; then
  echo "설치 실패. 아이폰이 같은 Wi-Fi에 있고 잠금이 풀려 있는지 본다." >&2
  exit 5
fi
# 마지막 성공 시각을 남긴다. schedule.sh의 예약이 이 파일의 나이를 보고 며칠 지났는지 센다.
STATE_DIR="${THINKTODO_STATE_DIR:-$HOME/.local/share/thinktodo-ios-install}"
mkdir -p "$STATE_DIR"
touch "$STATE_DIR/last-success"
echo "설치 끝: $(date '+%Y-%m-%d %H:%M'). 7일 안에 다시 돌린다."
