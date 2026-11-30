#!/usr/bin/env bash
# 운영 DB를 pg_dump로 받아 gzip으로 압축하고, rclone으로 VM 밖에 올린다. cron으로 돌리는 것을 전제로 한다.
#
#   server/scripts/backup.sh
#
# 환경 변수(모두 선택):
#   BACKUP_RCLONE_REMOTE  업로드 대상. rclone 형식 "리모트이름:버킷/경로"(예: backup:think-todo).
#                         없으면 로컬 파일만 남기고 경고한다.
#   BACKUP_DIR            로컬 덤프 폴더. 기본 $HOME/think-todo-backups (저장소 밖).
#   BACKUP_KEEP           로컬에 남길 덤프 개수. 기본 14. 넘는 오래된 것부터 지운다.
#   PROD_ENV_FILE         compose에 넘길 환경 파일. 기본 server/prod.env. 파일이 없으면 --env-file 없이
#                         현재 환경 변수만으로 compose를 부른다.
#   BACKUP_PING_URL       백업이 끝까지 성공하면 이 주소로 GET 요청을 한 번 보낸다(healthchecks.io 같은 감시
#                         서비스의 ping 주소). 없으면 아무것도 하지 않는다. 요청이 실패해도 백업은 성공으로 끝난다.
#                         주소에 비밀 토큰이 들어 있을 수 있어 출력에는 찍지 않는다.
#
# 덤프는 평문 SQL이다. restore.sh가 public 스키마를 비운 뒤 되돌리므로 DROP 문(--clean)은 넣지 않는다.
set -euo pipefail

SERVER_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BACKUP_DIR=${BACKUP_DIR:-$HOME/think-todo-backups}
BACKUP_KEEP=${BACKUP_KEEP:-14}
ENV_FILE=${PROD_ENV_FILE:-$SERVER_DIR/prod.env}

if ! [[ $BACKUP_KEEP =~ ^[1-9][0-9]*$ ]]; then
  echo "오류: BACKUP_KEEP은 1 이상의 정수여야 한다: $BACKUP_KEEP" >&2
  exit 2
fi

compose=(docker compose -f "$SERVER_DIR/compose.prod.yaml")
if [ -f "$ENV_FILE" ]; then
  compose+=(--env-file "$ENV_FILE")
fi

# 덤프에는 모든 할 일과 비밀번호 해시가 들어 있다. 나만 읽게 한다.
umask 077
mkdir -p "$BACKUP_DIR"

name="thinktodo-$(date -u +%Y%m%dT%H%M%SZ).sql.gz"
final="$BACKUP_DIR/$name"
tmp="$final.part"
# 중간에 실패하면 반쪽짜리 파일을 남기지 않는다(성공하면 이미 rename 돼서 지울 것이 없다).
trap 'rm -f "$tmp"' EXIT

# cron에는 TTY가 없으므로 -T가 필요하다. 접속 정보는 db 컨테이너 안의 환경 변수를 쓴다.
"${compose[@]}" exec -T db sh -c \
  'pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner --no-privileges' \
  | gzip > "$tmp"

# 압축이 온전하고, pg_dump가 끝까지 썼는지(마지막 줄 표식) 확인한다.
gzip -t "$tmp"
if ! gzip -dc "$tmp" | tail -n 5 | grep -q 'PostgreSQL database dump complete'; then
  echo "오류: 덤프가 끝까지 쓰이지 않았다" >&2
  exit 1
fi
mv "$tmp" "$final"
echo "덤프 완료: $final ($(wc -c < "$final" | tr -d ' ') bytes)"

# 오래된 로컬 덤프 정리. 업로드보다 먼저 해서, 업로드가 계속 실패해도 디스크가 차지 않게 한다.
# 이름에 UTC 시각이 들어 있어서 이름 역순이 최신순이다.
count=0
while IFS= read -r old; do
  count=$((count + 1))
  if [ "$count" -gt "$BACKUP_KEEP" ]; then
    rm -f -- "$old"
    echo "오래된 로컬 덤프 삭제: $(basename "$old")"
  fi
done < <(ls -1 "$BACKUP_DIR"/thinktodo-*.sql.gz 2>/dev/null | sort -r)

if [ -z "${BACKUP_RCLONE_REMOTE:-}" ]; then
  echo "경고: BACKUP_RCLONE_REMOTE가 없어 VM 밖으로 올리지 않았다. VM이 사라지면 이 백업도 사라진다." >&2
else
  if ! command -v rclone > /dev/null 2>&1; then
    echo "오류: BACKUP_RCLONE_REMOTE가 있는데 rclone이 설치돼 있지 않다" >&2
    exit 1
  fi
  rclone copyto "$final" "${BACKUP_RCLONE_REMOTE%/}/$name"
  echo "업로드 완료: ${BACKUP_RCLONE_REMOTE%/}/$name"
fi

# 여기까지 왔으면 이번 백업은 성공이다(위의 실패는 모두 exit로 끝났다). 감시 서비스에 알린다.
# 이 신호가 며칠째 안 오면 감시 서비스가 알려 준다. 신호 실패는 백업 실패가 아니므로 경고만 한다.
if [ -n "${BACKUP_PING_URL:-}" ]; then
  if curl -fsS -m 10 -o /dev/null "$BACKUP_PING_URL" 2> /dev/null; then
    echo "완료 신호를 보냈다."
  else
    echo "경고: 완료 신호를 보내지 못했다(백업은 성공했다)." >&2
  fi
fi
