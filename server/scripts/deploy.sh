#!/usr/bin/env bash
# VM에서 배포를 한 번 한다. GitHub Actions가 SSH로 부르는 것을 전제로 한다(docs/deploy.md 7장).
#
#   server/scripts/deploy.sh 40자리_커밋_SHA
#
# SHA는 인자로 받거나, SSH 접속의 authorized_keys에 command="…/deploy.sh"로 묶어 둔 경우 클라이언트가 보낸
# 명령(SSH_ORIGINAL_COMMAND)으로 받는다. 어느 쪽이든 소문자 16진수 40자리가 아니면 아무것도 하지 않고 끝난다.
# 이 키로는 이 스크립트 말고 아무것도 실행할 수 없고, 스크립트도 SHA 말고는 입력을 받지 않는다.
#
# 순서: git fetch -> git merge --ff-only SHA -> docker compose up -d --build -> 건강 확인
#
# 환경 변수(선택): PROD_ENV_FILE  compose에 넘길 환경 파일. 기본 server/prod.env. 파일이 없으면 --env-file 없이
#                                 현재 환경 변수만으로 compose를 부른다.
set -euo pipefail

sha=${1:-${SSH_ORIGINAL_COMMAND:-}}
# 받은 값은 정규식으로 확인한 뒤에만 쓴다. 틀렸을 때 그 값을 그대로 찍지 않는다(제어 문자가 섞일 수 있다).
if ! [[ $sha =~ ^[0-9a-f]{40}$ ]]; then
  echo "오류: 소문자 16진수 40자리 커밋 SHA 하나가 필요하다" >&2
  exit 2
fi

SERVER_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
ENV_FILE=${PROD_ENV_FILE:-$SERVER_DIR/prod.env}
REPO_DIR=$(git -C "$SERVER_DIR" rev-parse --show-toplevel)

compose=(docker compose -f "$SERVER_DIR/compose.prod.yaml")
if [ -f "$ENV_FILE" ]; then
  compose+=(--env-file "$ENV_FILE")
fi

cd "$REPO_DIR"
echo "배포 시작: $sha"
git fetch origin
# 앞으로만 간다. 로컬에 따로 커밋이 있거나 SHA가 이어지지 않으면 여기서 멈춘다.
git merge --ff-only "$sha"

# --build가 VM 메모리를 많이 쓴다(docs/deploy.md 4장). 스왑이 없는 1GB VM에서는 빌드 중에 서비스가 느려질 수 있다.
# --wait: 서비스가 running(healthcheck가 있으면 healthy)이 될 때까지 기다린다. 못 되면 0이 아닌 값으로 끝난다.
# 기본 빌드 증명 메타데이터가 켜져 있으면 빌드마다 이미지 식별자가 달라져, 바뀐 것이 없어도 app과 caddy가 매번 교체된다
# (로컬 Docker Desktop에서 확인했다). 끄면 이미지가 실제로 바뀐 서비스만 교체된다.
export BUILDX_NO_DEFAULT_ATTESTATIONS=1
"${compose[@]}" up -d --build --wait --wait-timeout 300

# 위 대기와 별개로, app이 실제로 응답하는지 한 번 더 본다. 실패하면 상태와 로그 끝을 남기고 실패로 끝낸다.
if ! "${compose[@]}" exec -T app curl -fsS http://localhost:8080/api/v1/health; then
  echo >&2
  echo "오류: 배포 뒤 건강 확인에 실패했다" >&2
  "${compose[@]}" ps >&2 || true
  "${compose[@]}" logs --tail 30 app >&2 || true
  exit 1
fi
echo
echo "배포 완료: $(git rev-parse HEAD)"

# 새 이미지를 만들면 이전 이미지가 이름 없이 남는다. 쓰지 않는 그런 이미지만 지운다. 실패해도 배포는 성공이다.
docker image prune -f > /dev/null 2>&1 || true
