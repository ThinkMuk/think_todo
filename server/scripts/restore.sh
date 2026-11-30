#!/usr/bin/env bash
# backup.sh가 만든 덤프로 운영 DB를 되돌린다. 지금 DB의 내용은 덮어써진다.
#
#   server/scripts/restore.sh [--yes] 덤프파일.sql.gz
#
# 순서
#   1. 덤프가 온전한지 본다(gzip, 끝 표식). 여기서 걸리면 아무것도 멈추지 않는다.
#   2. app을 멈추고, 지금 DB의 변경 번호(server_seq)를 읽어 둔다.
#   3. 한 트랜잭션으로 public 스키마를 지우고, 덤프로 다시 만들고, 변경 번호를 맞춘다.
#      오류가 나면 전체가 취소되어 DB는 복원 전 그대로다.
#   4. app을 시작한다. 2~3번 도중에 실패해도 app은 다시 시작한다.
#
# 변경 번호: 기기는 마지막으로 받은 번호(since)를 기억한다. 덤프의 번호는 그보다 작을 수 있으므로
# 복원 뒤 번호를 max(덤프의 번호, 복원 전 번호) + 1000 으로 올려 번호가 뒤로 가지 않게 한다
# (같은 서버를 복원할 때 기기는 그대로 쓴다). 복원 전 번호를 읽지 못하면 경고하고 덤프의 번호 + 1000으로만 맞춘다.
# DB를 잃고 새로 만든 서버에 복원한 경우가 그렇고, 이때는 기기가 전체를 다시 받게 해야 한다(docs/deploy.md 6장).
#
# 환경 변수: PROD_ENV_FILE(기본 server/prod.env. 파일이 없으면 --env-file 없이 현재 환경 변수만 쓴다).
set -euo pipefail

SERVER_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ENV_FILE=${PROD_ENV_FILE:-$SERVER_DIR/prod.env}
# 복원 전 번호를 읽은 뒤에 번호를 받아 간 요청이 있었더라도(app을 멈춘 뒤라 없어야 한다) 겹치지 않게 하는 여유.
SEQ_MARGIN=1000

yes=0
if [ "${1:-}" = "--yes" ]; then
  yes=1
  shift
fi
dump=${1:-}
if [ -z "$dump" ] || [ ! -f "$dump" ]; then
  echo "사용법: $0 [--yes] 덤프파일.sql.gz" >&2
  exit 2
fi

# app을 멈추기 전에 덤프를 확인한다. 끝까지 쓰이지 않은 덤프로 복원하면 데이터를 반쯤 잃는다.
gzip -t "$dump"
if ! gzip -dc "$dump" | tail -n 5 | grep -q 'PostgreSQL database dump complete'; then
  echo "오류: 덤프가 끝까지 쓰이지 않았다(끝 표식이 없다). 복원하지 않는다: $dump" >&2
  exit 1
fi

compose=(docker compose -f "$SERVER_DIR/compose.prod.yaml")
if [ -f "$ENV_FILE" ]; then
  compose+=(--env-file "$ENV_FILE")
fi

if [ "$yes" != 1 ]; then
  echo "운영 DB를 $dump 의 내용으로 덮어쓴다. 되돌릴 수 없다."
  read -r -p "계속하려면 restore 를 입력: " answer
  if [ "$answer" != "restore" ]; then
    echo "취소했다." >&2
    exit 1
  fi
fi

# 멈춘 app은 어떤 이유로 끝나든(오류, Ctrl-C) 다시 시작한다. 정상 종료 때는 아래에서 시작하고 이 표시를 지운다.
app_stopped=0
restart_app() {
  if [ "$app_stopped" = 1 ]; then
    echo "app을 다시 시작한다." >&2
    "${compose[@]}" start app >&2 || echo "경고: app을 시작하지 못했다. 직접 시작한다: docker compose -f compose.prod.yaml --env-file prod.env start app" >&2
  fi
}
trap restart_app EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# 앱이 붙어 있는 채로 테이블을 지우지 않게 먼저 멈춘다.
app_stopped=1
"${compose[@]}" stop app

# app이 멈춘 뒤라 이 값은 더 늘지 않는다. 한 번도 안 쓴 시퀀스는 last_value가 NULL이라 0으로 본다.
seq_sql="SELECT COALESCE(max(last_value), 0) FROM pg_sequences WHERE schemaname = 'public' AND sequencename = 'server_seq';"
prev_seq=$(printf '%s\n' "$seq_sql" | "${compose[@]}" exec -T db sh -c \
  'psql -q -At -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' 2>/dev/null) || prev_seq=
if ! [[ $prev_seq =~ ^[0-9]+$ ]]; then
  echo "경고: 복원 전 변경 번호를 읽지 못했다. 번호는 덤프의 값 + $SEQ_MARGIN 으로만 맞춘다." >&2
  prev_seq=0
else
  echo "복원 전 변경 번호: $prev_seq"
fi

# public 스키마를 통째로 지우고 시작하므로, 덤프를 뜬 뒤에 마이그레이션이 만든 테이블이 남아 새 마이그레이션과
# 충돌하는 일이 없다. 덤프는 --clean 없이 뜬다(backup.sh). 예전 덤프의 DROP ... IF EXISTS는 아무 일도 하지 않는다.
# 마지막 setval은 같은 트랜잭션 안이라 복원과 함께 반영되거나 함께 취소된다.
setval_sql="SELECT setval('public.server_seq', GREATEST((SELECT last_value FROM public.server_seq), $prev_seq) + $SEQ_MARGIN, true);"
if ! {
  echo "SET client_min_messages = warning;"
  echo "DROP SCHEMA public CASCADE;"
  echo "CREATE SCHEMA public;"
  gzip -dc "$dump"
  echo "$setval_sql"
} | "${compose[@]}" exec -T db sh -c \
  'psql -q -v ON_ERROR_STOP=1 --single-transaction -U "$POSTGRES_USER" -d "$POSTGRES_DB" -o /dev/null'; then
  echo "오류: 복원에 실패했다. 트랜잭션이 취소되어 DB는 복원 전 그대로다." >&2
  exit 1
fi

new_seq=$(printf '%s\n' "SELECT last_value FROM public.server_seq;" | "${compose[@]}" exec -T db sh -c \
  'psql -q -At -U "$POSTGRES_USER" -d "$POSTGRES_DB"' 2>/dev/null) || new_seq=?
echo "복원 후 변경 번호: $new_seq"

"${compose[@]}" start app
app_stopped=0
echo "복원 완료. app을 시작했다(healthy까지 1분쯤 걸린다: docker compose ps)."
if [ "$prev_seq" = 0 ]; then
  # 복원 전 번호가 없었다 = 빈 DB(새 서버)이거나 번호를 읽지 못했다. 기기가 기억하는 번호가 이 서버의 번호보다 클 수 있다.
  echo "복원 전 번호를 알 수 없었다. 이 서버를 쓰던 기기는 전체를 다시 받아야 한다. 서버 키를 새로 만들어 기기에 넣는다(docs/deploy.md 6장)."
fi
