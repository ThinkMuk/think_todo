#!/bin/bash
# 프로비저닝 프로파일이 만료되기 전에 install.sh를 돌리는 예약 작업(launchd)을 등록하거나 지운다.
# 무료 Apple 계정의 7일 만료를 넘기려고 쓴다.
#
# 사용:
#   tools/ios-install/schedule.sh install "<기기 이름>" [시] [분] [여유 시간]   (기본 9시 0분, 60시간)
#   tools/ios-install/schedule.sh run       예약 작업을 지금 한 번 깨운다(만료가 멀면 건너뛴다)
#   tools/ios-install/schedule.sh status    등록 상태, 마지막 설치 시각, 만료 시각, 마지막 로그
#   tools/ios-install/schedule.sh remove    예약을 지운다
#
# 동작:
#   - 매일 정해진 시각에 깨워서, 설치한 앱의 프로파일 만료까지 여유 시간보다 많이 남았으면 바로 끝낸다.
#     만료 시각은 install.sh가 설치할 때마다 적어 둔다(expires-at). 기록이 없으면 바로 설치한다.
#     "마지막 설치 뒤 며칠"로 세지 않는다: 7일은 프로파일 발급일부터 센다. install.sh가 설치할 때마다
#     프로파일을 새로 받으므로 보통은 설치 뒤 7일이지만, 새로 받지 못한 날에는 옛 만료일이 그대로 남는다.
#     만료일이 늘지 않았거나 설치가 실패한 날은 다음 날 다시 시도한다. 여유가 48시간보다 길면 만료 시각이
#     하루 중 언제든 만료 전에 두 번은 시도한다(기본 60시간).
#   - launchd가 띄운 프로세스는 데스크탑·문서 폴더를 읽지 못한다(macOS 개인정보 보호). 그래서 예약 작업은
#     저장소 밖의 작은 스크립트만 돌리고, 그 스크립트가 터미널 창을 열어 거기서 install.sh를 돌린다.
#     창은 끝난 뒤에도 남는다(결과를 보고 직접 닫는다).
#   - 기기 이름은 저장소 밖($STATE_DIR)에만 적힌다.
#   - 맥이 그 시각에 잠자기 중이면 깨어난 뒤에 돈다. 꺼져 있었으면 그날은 건너뛴다.
set -euo pipefail

LABEL="com.thinkmuk.thinktodo.ios-install"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/ThinkTodo-ios-install.log"
DOMAIN="gui/$(id -u)"
SCRIPT="$(cd "$(dirname "$0")" && pwd)/install.sh"
STATE_DIR="${THINKTODO_STATE_DIR:-$HOME/.local/share/thinktodo-ios-install}"
MARK="$STATE_DIR/last-success"
EXPIRES="$STATE_DIR/expires-at"
CHECK="$STATE_DIR/check.sh"
COMMAND="$STATE_DIR/install.command"

case "${1:-}" in
  install)
    DEVICE="${2:-}"
    HOUR="${3:-9}"
    MINUTE="${4:-0}"
    MARGIN_HOURS="${5:-60}"
    if [ -z "$DEVICE" ]; then
      echo "사용: $0 install \"<기기 이름>\" [시] [분] [여유 시간]" >&2
      exit 2
    fi
    if [ "$MARGIN_HOURS" -lt 25 ] || [ "$MARGIN_HOURS" -gt 144 ]; then
      echo "여유 시간은 25에서 144 사이여야 한다(하루에 한 번 보므로 24시간보다 길어야 만료 전에 걸린다)." >&2
      exit 2
    fi
    XCODEGEN_DIR="$(dirname "$(command -v xcodegen)")"
    mkdir -p "$(dirname "$PLIST")" "$(dirname "$LOG")" "$STATE_DIR"

    # 터미널 창에서 도는 쪽. 터미널은 데스크탑 폴더를 읽을 수 있다(처음 한 번 허용을 물을 수 있다).
    {
      echo '#!/bin/bash'
      echo 'set -o pipefail'
      printf 'export PATH=%q:"$PATH"\n' "$XCODEGEN_DIR"
      printf '/bin/bash %q %q 2>&1 | tee -a %q\n' "$SCRIPT" "$DEVICE" "$LOG"
      echo 'status=$?'
      echo 'echo'
      echo 'echo "끝났다(종료 코드 $status). 이 창은 닫아도 된다."'
    } >"$COMMAND"
    chmod +x "$COMMAND"

    # launchd가 매일 돌리는 쪽. 만료가 여유 시간 안으로 들어왔을 때(또는 만료 기록이 없을 때)만 터미널 창을 연다.
    {
      echo '#!/bin/bash'
      printf 'EXPIRES=%q\n' "$EXPIRES"
      printf 'MARGIN=%d\n' "$((MARGIN_HOURS * 3600))"
      echo 'AT="$(cat "$EXPIRES" 2>/dev/null)"'
      echo 'case "$AT" in'
      echo '  ""|*[!0-9]*) ;;'
      echo '  *)'
      echo '    LEFT=$(( AT - $(date +%s) ))'
      echo '    if [ "$LEFT" -ge "$MARGIN" ]; then'
      echo '      echo "$(date "+%Y-%m-%d %H:%M") 건너뜀: 만료까지 $((LEFT / 3600))시간"'
      echo '      exit 0'
      echo '    fi'
      echo '    ;;'
      echo 'esac'
      echo 'echo "$(date "+%Y-%m-%d %H:%M") 터미널 창에서 설치를 시작한다"'
      printf 'exec /usr/bin/open -a Terminal %q\n' "$COMMAND"
    } >"$CHECK"
    chmod +x "$CHECK"

    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    /usr/libexec/PlistBuddy \
      -c "Add :Label string $LABEL" \
      -c "Add :ProgramArguments array" \
      -c "Add :ProgramArguments:0 string /bin/bash" \
      -c "Add :ProgramArguments:1 string $CHECK" \
      -c "Add :StartCalendarInterval dict" \
      -c "Add :StartCalendarInterval:Hour integer $HOUR" \
      -c "Add :StartCalendarInterval:Minute integer $MINUTE" \
      -c "Add :StandardOutPath string $LOG" \
      -c "Add :StandardErrorPath string $LOG" \
      "$PLIST" >/dev/null
    launchctl bootstrap "$DOMAIN" "$PLIST"
    printf '등록: 매일 %02d:%02d에 보고 만료 %d시간 전부터 설치, 기기 "%s"\n로그: %s\n' "$HOUR" "$MINUTE" "$MARGIN_HOURS" "$DEVICE" "$LOG"
    ;;
  run)
    launchctl kickstart "$DOMAIN/$LABEL"
    echo "깨웠다. 만료가 멀면 건너뛴다. 로그: $LOG"
    ;;
  status)
    launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep -E "state =|last exit code|runs =" || echo "등록되어 있지 않다."
    if [ -f "$MARK" ]; then
      echo "마지막 설치: $(date -r "$(stat -f %m "$MARK")" '+%Y-%m-%d %H:%M')"
    else
      echo "마지막 설치: 기록 없음"
    fi
    AT="$(cat "$EXPIRES" 2>/dev/null || true)"
    case "$AT" in
      "" | *[!0-9]*) echo "만료: 기록 없음(다음 예약 때 바로 설치한다)" ;;
      *) echo "만료: $(date -r "$AT" '+%Y-%m-%d %H:%M')" ;;
    esac
    if [ -f "$LOG" ]; then tail -5 "$LOG"; fi
    ;;
  remove)
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST" "$CHECK" "$COMMAND"
    echo "예약을 지웠다. 로그와 마지막 설치 기록은 남는다: $LOG"
    ;;
  *)
    echo "사용: $0 install \"<기기 이름>\" [시] [분] [여유 시간] | run | status | remove" >&2
    exit 2
    ;;
esac
