#!/bin/bash
# install.sh를 며칠에 한 번 돌리는 예약 작업(launchd)을 등록하거나 지운다.
# 무료 Apple 계정의 7일 만료를 넘기려고 쓴다.
#
# 사용:
#   tools/ios-install/schedule.sh install "<기기 이름>" [시] [분] [일수]   (기본 9시 0분, 5일)
#   tools/ios-install/schedule.sh run       예약 작업을 지금 한 번 깨운다(일수가 안 찼으면 건너뛴다)
#   tools/ios-install/schedule.sh status    등록 상태, 마지막 설치 시각, 마지막 로그
#   tools/ios-install/schedule.sh remove    예약을 지운다
#
# 동작:
#   - launchd에는 "5일마다"가 없어서 매일 정해진 시각에 깨우고, 마지막 성공 뒤 일수가 안 찼으면 바로 끝낸다.
#     설치가 실패한 날은 표식이 안 바뀌므로 다음 날 다시 시도한다.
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
CHECK="$STATE_DIR/check.sh"
COMMAND="$STATE_DIR/install.command"

case "${1:-}" in
  install)
    DEVICE="${2:-}"
    HOUR="${3:-9}"
    MINUTE="${4:-0}"
    DAYS="${5:-5}"
    if [ -z "$DEVICE" ]; then
      echo "사용: $0 install \"<기기 이름>\" [시] [분] [일수]" >&2
      exit 2
    fi
    if [ "$DAYS" -lt 1 ] || [ "$DAYS" -gt 6 ]; then
      echo "일수는 1에서 6 사이여야 한다(7일째에 만료된다)." >&2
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

    # launchd가 매일 돌리는 쪽. 일수가 찼을 때만 터미널 창을 연다. 반나절 여유를 둬서 같은 시각의 5일째에 걸리게 한다.
    {
      echo '#!/bin/bash'
      printf 'MARK=%q\n' "$MARK"
      printf 'LIMIT=%d\n' "$((DAYS * 86400 - 43200))"
      echo 'if [ -f "$MARK" ]; then'
      echo '  AGE=$(( $(date +%s) - $(stat -f %m "$MARK") ))'
      echo '  if [ "$AGE" -lt "$LIMIT" ]; then'
      echo '    echo "$(date "+%Y-%m-%d %H:%M") 건너뜀: 마지막 설치 뒤 $((AGE / 3600))시간"'
      echo '    exit 0'
      echo '  fi'
      echo 'fi'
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
    printf '등록: %d일에 한 번, %02d:%02d, 기기 "%s"\n로그: %s\n' "$DAYS" "$HOUR" "$MINUTE" "$DEVICE" "$LOG"
    ;;
  run)
    launchctl kickstart "$DOMAIN/$LABEL"
    echo "깨웠다. 일수가 안 찼으면 건너뛴다. 로그: $LOG"
    ;;
  status)
    launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep -E "state =|last exit code|runs =" || echo "등록되어 있지 않다."
    if [ -f "$MARK" ]; then
      echo "마지막 설치: $(date -r "$(stat -f %m "$MARK")" '+%Y-%m-%d %H:%M')"
    else
      echo "마지막 설치: 기록 없음(다음 예약 때 바로 설치한다)"
    fi
    if [ -f "$LOG" ]; then tail -5 "$LOG"; fi
    ;;
  remove)
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST" "$CHECK" "$COMMAND"
    echo "예약을 지웠다. 로그와 마지막 설치 기록은 남는다: $LOG"
    ;;
  *)
    echo "사용: $0 install \"<기기 이름>\" [시] [분] [일수] | run | status | remove" >&2
    exit 2
    ;;
esac
