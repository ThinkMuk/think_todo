# 배포 가이드

서버(Spring Boot + PostgreSQL)를 VM 한 대에 Docker Compose로 올리는 순서다. 구성은 세 컨테이너다.

- `caddy`: 80/443을 받는다. HTTPS 인증서를 자동으로 받고, `/api/v1/health`를 뺀 모든 경로에 요청 제한을 건다.
- `app`: Spring Boot 서버. 바깥에 포트를 열지 않는다. Caddy만 접근한다.
- `db`: PostgreSQL 17. 바깥에 포트를 열지 않는다. 데이터는 Docker 볼륨에 있다.

지금 운영 중인 구성 전체는 그림 [deploy-architecture.svg](deploy-architecture.svg)에 있다.

파일은 `server/compose.prod.yaml`, `server/Caddyfile`, `server/caddy/Dockerfile`, `server/prod.env.example`, `server/scripts/`, `.github/workflows/deploy.yml`이다. 아래 명령은 따로 적지 않으면 VM에서 저장소의 `server/` 폴더에 들어가서 실행한다.

## 1. 클라우드 계정과 VM

Oracle Cloud Always Free를 쓴다. 홈 리전은 Japan Central (Osaka, `ap-osaka-1`)이고, VM은 `VM.Standard.E2.1.Micro`(x86_64, 1 OCPU 버스트형, 메모리 1GB, Always Free 대상)다. 처음에는 ARM `VM.Standard.A1.Flex`(2 OCPU, 12GB)를 만들려 했으나 세 번 모두 용량 부족으로 실패해서 E2.1.Micro로 시작했다. 나중에 A1이 잡히면 6장의 백업·복원으로 옮긴다. 계정을 Upgrade(Pay As You Go)로 전환하지 않는다. 전환하지 않으면 과금되지 않는다. 무료 조건은 업체마다, 시기마다 바뀔 수 있으므로 배포 시점에 무료 조건(기간, 한도, 신용카드 등록 여부, 한도를 넘었을 때 과금 여부)을 다시 확인한다. 다른 클라우드를 쓰더라도 아래 요건은 같다.

VM에 필요한 것만 적는다.

- Linux(이 문서의 명령은 Ubuntu 기준).
- Docker Engine과 Compose 플러그인. 설치는 Docker 공식 문서(https://docs.docker.com/engine/install/)를 따르고, 설치 뒤 `sudo usermod -aG docker $USER`로 sudo 없이 쓰게 한다(다시 로그인해야 적용된다). Oracle Cloud의 Ubuntu에서는 설치하기 전에 아래 "Oracle Cloud에서 주의할 것"의 VM 안 방화벽 설정을 먼저 한다.
- 80/tcp, 443/tcp, 443/udp(HTTP/3)가 인터넷에서 들어올 수 있게 연다. 클라우드의 방화벽(보안 그룹)과 VM 안의 방화벽 둘 다 확인한다.
- 22/tcp(SSH). 7장의 자동 배포가 GitHub의 서버에서 SSH로 들어오므로 22번을 열어 둬야 한다. GitHub 쪽 주소 범위가 넓어서 IP로 좁히기는 어렵다. 대신 비밀번호 로그인을 끄고 키 로그인만 허용한다.
- 고정 IP. VM을 껐다 켜도 바뀌지 않는 공인 IP여야 한다(2장에서 도메인을 이 IP에 연결한다). Oracle의 공인 IP는 임시(ephemeral)라서 어디까지 이 요건을 채우는지는 아래 "Oracle Cloud에서 주의할 것"에 적었다.
- 메모리는 1GB 안팎이면 돈다. 이 구성은 놀고 있을 때 컨테이너 셋이 합쳐 350MB 안팎을 쓴다(로컬 시험에서 측정). 다만 처음 이미지를 빌드할 때(Maven, Go 빌드)는 더 쓰므로 1GB VM에서는 스왑을 만들어 둔다.

```bash
sudo fallocate -l 2G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
```

저장소를 VM에 받는다. 비공개 저장소라면 VM에서 읽기 전용 deploy key를 만들어 GitHub 저장소의 Deploy keys에 등록한 뒤 받는다.

```bash
git clone <저장소 주소> ~/think-todo
```

이 경로(`/home/사용자/think-todo`)를 5장의 cron과 7장의 authorized_keys 줄에 적는다.

### Oracle Cloud에서 주의할 것

**VM 안 방화벽(iptables).** Ubuntu OCI 이미지는 VM 안의 iptables가 22번 외의 들어오는 연결을 거부한다. 클라우드 쪽 보안 목록에서 80/443을 열어도 이것만으로는 부족하고, VM 안에서도 80/tcp, 443/tcp, 443/udp를 열어 저장해야 한다. **Docker를 설치하기 전에** 한다. Docker가 뜬 뒤에 저장하면 Docker가 만든 규칙까지 저장 파일에 들어간다.

```bash
sudo iptables -L INPUT --line-numbers
n=$(sudo iptables -L INPUT --line-numbers | awk '/REJECT/{print $1; exit}')
sudo iptables -I INPUT "$n" -p tcp --dport 80 -j ACCEPT
sudo iptables -I INPUT "$n" -p tcp --dport 443 -j ACCEPT
sudo iptables -I INPUT "$n" -p udp --dport 443 -j ACCEPT
sudo netfilter-persistent save
```

첫 명령의 출력에서 `REJECT` 줄이 있는지 먼저 본다. 줄이 없으면 `n`이 비어서 `-I`가 실패한다. 2026-12-01 실제 VM에서 iptables 설정을 마쳤고 80·443이 밖에서 열렸다(11장).

**공인 IP는 임시(ephemeral)다.** 인스턴스를 만들 때 붙은 공인 IPv4는 예약 IP가 아니다. OCI 문서 기준으로 인스턴스를 정지·재시작해도 유지되고, 인스턴스를 종료(terminate)하면 사라진다. 직접 재시작해 확인하지는 않았다. 그래서 위의 "고정 IP" 요건은 정지·재시작에 한해 문서에 기대고 있다. A1로 옮기거나 인스턴스를 종료하고 새로 만들면 IP가 바뀌므로, 그때 2장의 DDNS 레코드를 새 IP로 고친다. 고치는 동안 앱은 서버에 닿지 못한다.

**1GB에서는 첫 빌드를 나눠서 한다.** `up -d --build`로 한 번에 빌드하면 `app`의 Maven 빌드와 `caddy`의 Go 빌드가 겹쳐 메모리를 더 쓸 수 있다. 위 스왑을 만든 뒤, 4장의 첫 배포에서 이미지를 따로 빌드하고 `up -d`만 한다.

```bash
cd ~/think-todo/server
docker compose -f compose.prod.yaml --env-file prod.env build caddy
docker compose -f compose.prod.yaml --env-file prod.env build app
docker compose -f compose.prod.yaml --env-file prod.env up -d
```

이렇게 나눠서 2026-12-01 실제 VM에서 스왑 2GB를 둔 채로 1GB에서 버텼다(4장, 11장).

## 2. 도메인

Caddy가 HTTPS 인증서를 받으려면 도메인이 필요하다. 도메인을 사거나 DDNS 서비스의 무료 호스트 이름을 쓴다(이용 조건은 가입 시점에 확인한다). 어느 쪽이든 A 레코드가 VM의 고정 IP(IPv4)를 가리키게 한다. AAAA 레코드(IPv6)는 만들지 않는다. IPv6로 들어온 요청은 Docker의 기본 브리지 네트워크를 지나면서 클라이언트 IP가 하나의 내부 주소로 보이고, 그러면 10장의 요청 제한 카운터를 모든 IPv6 요청이 나눠 쓰게 되기 때문이다.

확인:

```bash
dig +short todo.example.com     # VM의 공인 IP가 나와야 한다
```

DNS가 아직 VM을 가리키지 않은 채로 4장의 첫 배포를 하면 인증서 발급이 실패한다. 실패를 반복하면 인증서 발급 업체의 횟수 제한에 걸릴 수 있으니, 이 단계를 먼저 끝낸다.

## 3. prod.env 만들기

```bash
cd ~/think-todo/server
cp prod.env.example prod.env
chmod 600 prod.env
```

`prod.env`는 git에 올리지 않는다(`.gitignore`에 들어 있다). 이 파일은 VM에만 있다. 편집기로 열어 아래 값을 채운다.

| 변수          | 의미                                                                                              | 만드는 법                      |
| ------------- | ------------------------------------------------------------------------------------------------- | ------------------------------ |
| `DOMAIN`      | 2장의 도메인. `https://`나 경로 없이 이름만                                                       | 예: `todo.example.com`         |
| `DB_PASSWORD` | DB 비밀번호                                                                                       | `openssl rand -base64 24` 출력 |
| `APP_API_KEY` | 앱과 적재 도구가 요청마다 보내는 키. 32자 이상, 공백 없는 보이는 ASCII. 아니면 서버가 뜨지 않는다 | `openssl rand -base64 48` 출력 |

선택 변수는 `prod.env.example`에 주석으로 있다(`DB_USER`, `JAVA_TOOL_OPTIONS`, `HTTP_PORT`, `HTTPS_PORT`). 운영에서는 `HTTP_PORT`, `HTTPS_PORT`를 건드리지 않는다.

주의할 점:

- `DB_PASSWORD`는 DB를 처음 만들 때만 적용된다. 이미 만든 뒤에 이 값만 바꾸면 서버와 DB의 비밀번호가 어긋나 서버가 못 뜬다.
- `APP_API_KEY`가 규칙에 맞지 않으면 compose는 통과하지만 `app`이 시작하지 못한다. 이유는 `app` 로그(4장)에 나오고 값은 나오지 않는다.
- 위 명령의 출력에는 `$`가 없다. 키를 직접 정하더라도 `$`는 넣지 않는다. compose가 `$` 뒤를 변수 이름으로 읽어서 서버가 받는 값이 기기에 넣은 값과 달라진다.
- 이 파일의 값을 채팅이나 이슈에 붙이지 않는다.
- 키가 새었다고 의심되면 바로 바꾼다(아래).
- 이 파일은 VM과 함께 사라진다(VM이 없어지면 복구할 수 없다). 값 전체를 비밀번호 관리자에 따로 보관한다. 어느 값이 같아야 하고 어느 값은 새로 만들어도 되는지는 6장에 있다.

### 키 바꾸는 절차

키는 서버에 하나뿐이라 바꾸는 순간 옛 키는 거절된다. 유예 구간은 없다.

1. 새 키를 만든다.

   ```bash
   openssl rand -base64 48
   ```

2. VM의 `prod.env`에서 `APP_API_KEY` 값을 새 키로 바꾸고, 비밀번호 관리자에 보관한 값도 같이 바꾼다.
3. `app` 컨테이너를 다시 만든다. `restart`는 환경 변수를 다시 읽지 않으므로 쓰지 않는다.

   ```bash
   cd ~/think-todo/server
   docker compose -f compose.prod.yaml --env-file prod.env up -d --no-deps --force-recreate app
   ```

   `app`이 다시 뜨는 1분쯤 응답이 끊긴다(4장).

4. 모든 기기의 설정 화면에 새 키를 넣고 저장한 뒤 "연결 확인"을 누른다. 그 전까지 기기는 "키가 거절됨"을 표시하고 동기화하지 않는다. 로컬 데이터는 그대로 쓸 수 있다.
5. 기기는 키가 바뀌면 받은 위치를 0으로 되돌려 서버 데이터를 처음부터 다시 받는다. 로컬 데이터는 지워지지 않는다.

## 4. 첫 배포

```bash
cd ~/think-todo/server
docker compose -f compose.prod.yaml --env-file prod.env up -d --build
```

첫 빌드에는 몇 분 걸린다(서버 Maven 빌드, Caddy 플러그인 빌드). 필수 변수가 비어 있으면 compose가 어떤 변수가 비었는지 알려 주고 멈춘다. 메모리 1GB VM(1장의 Oracle E2.1.Micro)에서는 위 한 줄 대신 1장 "Oracle Cloud에서 주의할 것"의 순서(`build caddy`, `build app`, `up -d`)로 한다.

실제 측정(2026-12-01, Oracle E2.1.Micro 1GB + 스왑 2GB): 첫 빌드는 `build caddy` 22분 4초, `build app` 7분 19초였다. 이 순서대로 따로 돌렸고 OOM은 없었다.

상태 확인:

```bash
docker compose -f compose.prod.yaml --env-file prod.env ps
```

`db`, `app`이 `healthy`이고, 포트는 `caddy`만 `0.0.0.0:80->80/tcp, 0.0.0.0:443->443/tcp`처럼 나와야 한다. `app`과 `db`에는 `8080/tcp`, `5432/tcp`만 보이고 `->`가 없어야 한다(안에서만 열려 있다는 뜻).

동작 확인:

```bash
curl https://todo.example.com/api/v1/health
```

`{"status":"ok"}`가 나오면 된다. 인증서를 처음 받는 데 몇십 초 걸릴 수 있다. 안 되면 로그를 본다.

```bash
docker compose -f compose.prod.yaml --env-file prod.env logs --tail 50 caddy
docker compose -f compose.prod.yaml --env-file prod.env logs --tail 50 app
```

자주 만나는 원인: DNS가 아직 안 맞음(2장), 80/443이 방화벽에 막힘(1장), 1GB VM에서 빌드 중 메모리 부족(스왑).

이후 코드를 갱신할 때는 같은 `up -d --build`를 다시 실행하면 바뀐 이미지의 서비스만 교체한다. 7장을 설정하면 `main`에 올릴 때 자동으로 이 일을 한다. `Caddyfile`도 이미지 안에 들어 있어서, 그 파일만 바꿔도 `caddy` 컨테이너가 새로 만들어져 교체된다(로컬에서 아래 `BUILDX_NO_DEFAULT_ATTESTATIONS=1`을 준 상태로 확인했다: `caddy`만 교체되고 `app`, `db`는 그대로였다).

다만 빌드 증명 메타데이터가 기본으로 켜진 환경에서는 빌드마다 이미지 식별자가 달라져, 바뀐 것이 없어도 `app`과 `caddy`가 매번 교체된다(로컬 Docker Desktop에서 확인했다). 교체되는 동안 `app`이 다시 뜨는 1분쯤 응답이 끊긴다. 손으로 실행할 때 `BUILDX_NO_DEFAULT_ATTESTATIONS=1 docker compose ...`처럼 앞에 붙이면 막을 수 있고, `deploy.sh`는 이미 이 값을 넣고 돈다. Oracle VM(Linux)에서 바뀐 것 없이 다시 배포했을 때는 빌드 단계가 전부 캐시에서 나왔고 컨테이너도 교체되지 않았다(Actions 배포 잡 15초).

**메모리 1GB VM에서 `--build`의 위험.** `up -d --build`는 서비스가 돌고 있는 채로도 이미지를 다시 빌드한다. Maven 빌드와 Caddy 이미지의 Go 빌드는 메모리를 많이 써서, 이미 컨테이너 셋이 350MB 안팎을 쓰는 1GB VM에서는 빌드 중에 메모리가 모자랄 수 있다. 그러면 빌드가 죽거나, 리눅스가 메모리를 확보하려고 돌고 있는 `app`이나 `db` 프로세스를 강제로 끝낼 수 있다(일반적인 위험이고, 이 구성으로 1GB VM에서 재현해 본 것은 아니다). 1장의 스왑을 반드시 만들어 두고, 빌드하는 몇 분 동안 서버가 느려질 수 있다고 생각한다. 이 일이 잦아지면 메모리가 더 큰 VM으로 옮기거나, 이미지를 다른 곳에서 빌드해 레지스트리로 받는 방식을 검토한다(지금은 채택하지 않았다. 11장).

DB 데이터는 이름이 고정된 볼륨 `think-todo-prod-db-data`에 있다. 저장소 폴더 이름이나 프로젝트 이름을 바꿔도 같은 볼륨을 쓴다. `docker compose down`은 볼륨을 지우지 않지만 `docker compose down -v`와 `docker volume rm`은 이 볼륨을 지워서 모든 데이터를 잃는다. 운영 VM에서는 `-v`를 쓰지 않는다. 인증서가 있는 `think-todo-prod-caddy-data`도 지우면 인증서를 다시 받아야 하고 발급 횟수 제한에 걸릴 수 있다. 볼륨 이름은 환경 변수 `DB_VOLUME_NAME`, `CADDY_DATA_VOLUME_NAME`, `CADDY_CONFIG_VOLUME_NAME`으로 바꿀 수 있는데, 이는 로컬에서 운영용 이름과 겹치지 않게 시험할 때를 위한 것이다. 운영에서는 설정하지 않는다.

## 5. 백업

DB 전체를 `pg_dump`로 받아 gzip으로 압축하고, rclone으로 VM 밖에 올린다. VM 안에만 백업을 두면 VM이 사라질 때 같이 사라지므로 VM 밖 저장소가 필요하다.

### 저장소 정하기

rclone이 지원하는 저장소(클라우드 객체 저장소, 개인 클라우드 드라이브 등) 중 하나를 고른다. 무료 용량과 조건은 배포 시점에 확인한다. 덤프에는 모든 할 일 내용이 들어 있으므로 비공개로 둔다. 더 조심하려면 rclone의 crypt 리모트로 암호화해서 올린다.

### rclone 설정

rclone 설치는 공식 문서(https://rclone.org/install/)를 따른다.

```bash
rclone config          # 새 리모트를 만든다. 이름은 예를 들어 backup
rclone lsd backup:     # 접속이 되는지 확인
```

### 지금 쓰는 구성: Google Drive

저장소는 Google Drive다. rclone 리모트 이름은 `backup`, 업로드 대상은 `backup:think-todo`, 범위(scope)는 `drive.file`이다.

- rclone의 공용 client_id 대신 직접 만든 Google Cloud 프로젝트(`think-todo-backup`)의 OAuth 클라이언트(데스크톱 앱 유형, 이름 `rclone-vm`)에서 나온 client_id와 secret을 `rclone config`에 넣었다. 공용 client_id는 여러 사람이 할당량을 나눠 쓰고, rclone도 본인 것을 만들라고 안내한다.
- OAuth 동의 화면은 External에 "In production"으로 게시했다. Testing 상태로 두면 리프레시 토큰이 7일 뒤 만료되어 cron 백업이 조용히 끊긴다. `drive.file`만 쓰는 구성에서는 심사 제출 없이 게시됐다.
- 게시하려면 홈페이지 URL, 개인정보처리방침 URL, Authorized domain이 필요했다. 그래서 `server/Caddyfile`에 `/`와 `/privacy` 정적 안내 페이지를 두었다(인증 없이 열린다). 동의 화면 Branding에 `https://<도메인>/`, `https://<도메인>/privacy`를, Authorized domain에 도메인을 넣었다. DuckDNS 하위 이름도 받아들여졌다. 이 두 경로를 지우면 동의 화면의 URL이 깨진다.
- `drive.file`은 그 client_id가 만든 파일만 보인다. client_id를 바꾸면 이전에 올린 폴더가 `rclone ls`에 `directory not found`로 나온다. 오류가 아니다. `backup.sh`를 한 번 돌리면 새 폴더가 생긴다(Drive에는 같은 이름 폴더가 둘이 된다).
- VM에는 브라우저가 없어서 rclone 인증은 `rclone config`의 원격(headless) 절차로 했다. 절차는 https://rclone.org/remote_setup/ 를 따른다.
- 2026-12-01에 수동 실행으로 덤프 1개가 Drive에 올라간 것과 cron 등록(`crontab -l`)을 확인했다. cron이 실제로 03:17에 돈 것과 복원 시험(6장)은 아직 확인하지 않았다.

### 수동으로 한 번 돌려 보기

```bash
mkdir -p ~/think-todo-backups
BACKUP_RCLONE_REMOTE=backup:think-todo ~/think-todo/server/scripts/backup.sh
```

`~/think-todo-backups/thinktodo-날짜T시각Z.sql.gz`가 생기고 `업로드 완료` 줄이 나와야 한다. 환경 변수 `BACKUP_RCLONE_REMOTE`가 없으면 로컬에만 남기고 경고를 출력한다(종료 코드는 0이다).

| 변수                   | 기본값                 | 뜻                                                 |
| ---------------------- | ---------------------- | -------------------------------------------------- |
| `BACKUP_RCLONE_REMOTE` | 없음                   | 업로드 대상. `리모트이름:버킷/경로` 형식           |
| `BACKUP_DIR`           | `~/think-todo-backups` | 로컬 덤프 폴더(저장소 밖)                          |
| `BACKUP_KEEP`          | 14                     | 로컬에 남길 덤프 개수. 넘으면 오래된 것부터 지운다 |
| `BACKUP_PING_URL`      | 없음                   | 백업이 성공하면 GET 요청을 한 번 보낼 감시 주소    |

로컬 정리만 한다. VM 밖 저장소의 오래된 덤프는 스스로 지워지지 않으므로, 저장소 쪽의 보존 기간(라이프사이클) 설정을 쓰거나 가끔 직접 정리한다.

### cron

```bash
crontab -e
```

```
PATH=/usr/local/bin:/usr/bin:/bin
BACKUP_RCLONE_REMOTE=backup:think-todo
BACKUP_KEEP=14
# BACKUP_PING_URL=감시 서비스가 준 주소(아래 "백업이 멈춘 것을 알아채기")
17 3 * * * /home/사용자/think-todo/server/scripts/backup.sh >> /home/사용자/think-todo-backups/backup.log 2>&1
```

매일 03:17에 한 번 돈다. 이 사용자가 `docker` 그룹에 있어야 한다. 로그 폴더는 위에서 `mkdir -p`로 미리 만들어 둔다. 백업 주기가 곧 사고 때 잃을 수 있는 최대 기간이다. 하루에 한 번이면 최대 하루치다.

며칠 뒤 `backup.log`에 오류가 없고 VM 밖 저장소에 파일이 쌓이는지 한 번 확인한다.

### 백업이 멈춘 것을 알아채기(선택)

cron이 조용히 멈추거나 VM이 꺼져 있어도 아무 알림이 없다. `BACKUP_PING_URL`에 감시 서비스(healthchecks.io 같은, 일정 시간 신호가 없으면 알려 주는 서비스)가 준 ping 주소를 넣으면, 백업이 끝까지 성공했을 때만 `backup.sh`가 그 주소로 `curl -fsS`를 한 번 보낸다. 감시 서비스에서 주기를 하루 남짓으로 두고 알림 받을 곳을 정해 두면, 신호가 안 오는 날 알려 준다. 변수가 없으면 아무것도 하지 않는다. 신호 전송이 실패해도 백업은 성공으로 끝나고 경고만 남는다. 주소에 비밀 토큰이 들어 있을 수 있어서 스크립트는 주소를 출력하지 않는다. VM 밖으로 올리지 않는 경우(`BACKUP_RCLONE_REMOTE` 없음)에도 덤프가 만들어지면 신호를 보내므로, 감시는 업로드까지 성공했는지가 아니라 백업이 돌았는지를 알려 준다. 로컬 시험에서 성공 시 요청 1건, 404나 연결 실패 시 경고와 종료 코드 0, 변수 없음 또는 백업 실패 시 요청 0건을 확인했다.

## 6. 복원

복원은 지금 DB를 덤프의 내용으로 덮어쓴다. 되돌릴 수 없다. 스크립트는 `public` 스키마를 통째로 지우고 덤프로 다시 만들기 때문에, 덤프를 뜬 뒤에 생긴 테이블이나 데이터는 남지 않는다.

1. 덤프 파일을 준비한다. 로컬 `~/think-todo-backups/`에 있으면 그대로 쓴다. VM이 새것이면 VM 밖 저장소에서 받는다.

   ```bash
   rclone ls backup:think-todo
   rclone copyto backup:think-todo/thinktodo-20261130T031700Z.sql.gz ~/restore.sql.gz
   ```

   **새 VM에 복원하는 경우.** 먼저 1~4장을 끝내서 빈 DB로 한 번 띄운다. 이때 `prod.env`가 문제다. 이 파일은 옛 VM과 함께 사라졌으므로(3장), 평소에 비밀번호 관리자에 보관해 둔 값으로 새로 만든다. 값마다 사정이 다르다. 서버 쪽에서 DB 내용과 맞아야 하는 값은 없고, 기기와 맞아야 하는 것만 있다.

   | 변수                     | 새로 만들어도 되나                                                 | 이유                                                                                    |
   | ------------------------ | ------------------------------------------------------------------ | --------------------------------------------------------------------------------------- |
   | `DB_PASSWORD`, `DB_USER` | 된다                                                               | 덤프는 SQL이고 비밀번호나 소유자를 담지 않는다. 빈 DB를 만들 때 정한 값이 그대로 쓰인다 |
   | `APP_API_KEY`            | 된다. 다만 모든 기기의 설정 화면(9장)에 같은 값이 들어 있어야 한다 | 키는 DB가 아니라 이 값에만 있다. 데이터 테이블에는 키나 사용자 정보가 없다              |
   | `DOMAIN`                 | 같은 도메인을 새 VM의 IP로 다시 연결하는 편이 좋다                 | 도메인이 바뀌면 모든 기기의 서버 주소(9장)를 고쳐야 한다                                |

2. 복원한다.

   ```bash
   ~/think-todo/server/scripts/restore.sh ~/restore.sql.gz
   ```

   `restore`를 입력하라고 묻는다. 스크립트는 아래 순서로 한다.

   1. 덤프가 gzip으로 온전하고 끝 표식(`PostgreSQL database dump complete`)이 있는지 본다. 여기서 걸리면 `app`을 멈추지 않고 끝낸다(백업이 도중에 끊긴 파일을 막는다). 다른 덤프를 쓴다.
   2. `app`을 멈추고 지금 DB의 변경 번호(`server_seq`)를 읽어 둔다.
   3. 한 트랜잭션으로 `public` 스키마를 지우고, 덤프로 다시 만들고, 변경 번호를 맞춘다. 중간에 오류가 나면 전체가 취소되어 DB는 복원 전 그대로다.
   4. `app`을 시작한다. `app`이 healthy가 되기까지 1분쯤 걸린다.

   복원이 오류로 끝나거나 Ctrl-C로 끊겨도 스크립트는 멈춘 `app`을 다시 시작한다. 원인을 고친 뒤 다시 실행한다. `app` 시작까지 실패하면 경고가 나오므로 직접 시작한다.

   ```bash
   cd ~/think-todo/server
   docker compose -f compose.prod.yaml --env-file prod.env start app
   ```

3. 확인한다.

   ```bash
   curl https://todo.example.com/api/v1/health
   ```

4. 기기에서 할 일은 어느 경우인지에 따라 다르다.

   서버는 변경이 생길 때마다 번호(`server_seq`)를 올려 매기고, 기기는 마지막으로 받은 번호(`since`)를 기억해 그보다 큰 변경만 받는다. 덤프의 번호는 지금 서버의 번호보다 작을 수 있다. 번호가 뒤로 가면, 복원 뒤 서버에 생기는 변경 중 번호가 기기의 기억값 이하인 것을 기기가 받지 못한다. 그래서 스크립트는 복원 뒤 번호를 `max(덤프의 번호, 복원 전 번호) + 1000`으로 올린다.

   - **같은 VM에서 복원한 경우(DB가 남아 있고 되돌리기만 한 경우): 기기에서 할 일이 없다.** 복원 전 번호를 읽어 두었다가 그보다 뒤로 가지 않게 맞추므로 기기는 그대로 이어서 쓴다. 로컬 시험에서 복원 전 번호 28, 덤프의 번호 14였을 때 복원 뒤 번호는 1028이었고, 그 뒤 첫 `push`의 `serverSeq`는 1042로 이전 최대값 28보다 컸다.
   - **DB를 잃고 새 서버에 복원한 경우(복원 전 번호가 없거나 읽을 수 없다): `APP_API_KEY`를 새로 만들고, 각 기기의 설정 화면에 새 키를 넣는다.** 새 서버의 번호는 덤프의 번호에 1000을 더한 값인데, 기기는 DB를 잃기 전의 더 큰 번호를 기억하고 있을 수 있다. 앱은 키나 서버 주소가 바뀌면 받은 번호를 0으로 되돌려 처음부터 받아서 어긋남이 풀린다. 같은 키와 같은 도메인을 그대로 쓰면 기기가 번호를 되돌리지 않으므로 새 키를 쓴다. 스크립트는 복원 전 번호가 없었을 때 끝에 이 안내를 출력한다. 로컬 시험에서 빈 DB에 복원했을 때(복원 전 0, 복원 뒤 1014)와 복원 전 번호를 읽지 못하게 막았을 때(경고 출력, 복원 뒤 1014) 모두 이 안내가 나왔다.

백업 이후에 기기에서 만든 변경은 서버에서 사라진다. 기기에는 남아 있지만 이미 보냈다고 표시되어 있어서 서버로 자동으로 다시 올라간다고 가정하지 않는다.

## 7. GitHub Actions 자동 배포

`.github/workflows/deploy.yml`은 `main`에 `server/` 변경이 올라오거나 Actions 탭에서 수동 실행(workflow_dispatch)을 하면 아래를 한다.

1. `./mvnw -q test`로 서버 테스트를 돌린다(통합 테스트가 Testcontainers로 PostgreSQL을 띄운다).
2. 통과하면 VM에 SSH로 들어가 방금 테스트한 커밋의 SHA(`$GITHUB_SHA`) 하나만 보낸다. 그 밖의 명령은 워크플로가 보내지 않는다.

VM에서는 `server/scripts/deploy.sh`가 그 SHA를 받아 아래 순서로 한다.

1. SHA가 소문자 16진수 40자리인지 확인한다. 아니면 아무것도 하지 않고 종료 코드 2로 끝난다. 틀린 입력은 출력하지 않는다.
2. `git fetch origin` 뒤 `git merge --ff-only <SHA>`로 코드를 받는다. 지금 VM의 코드에서 앞으로만 가는 경우에만 진행하고, 이어지지 않으면 여기서 멈춘다. 이미 그 SHA 이후를 받은 상태라면 합칠 것이 없어 지금 코드 그대로 다음 단계로 간다.
3. `docker compose -f compose.prod.yaml --env-file prod.env up -d --build --wait --wait-timeout 300`을 실행한다. `app`이 5분 안에 healthy가 되지 않으면 실패한다. `prod.env`가 없으면 `--env-file` 없이 현재 환경 변수로 부른다.
4. `app` 안에서 `/api/v1/health`를 한 번 더 호출해 응답을 확인한다. 실패하면 컨테이너 상태와 `app` 로그 끝 30줄을 남기고 종료 코드 1로 끝난다. 이 종료 코드가 SSH를 거쳐 Actions 단계를 실패로 만든다.

처음 배포(4장)는 손으로 하고, 이 자동 배포는 그 뒤에 켠다. VM에 `prod.env`가 이미 있어야 한다.

이 방식에서 배포 키로 VM에 시킬 수 있는 일은 "이 SHA로 올려라"뿐이다(아래 `authorized_keys` 설정). 키가 새도 임의 명령은 못 돌린다. 다만 `origin`에 있고 VM의 현재 코드에서 앞으로 이어지는 커밋이면 그 SHA로 배포는 시킬 수 있다. 워크플로의 deploy 잡은 `main`에서만 돌지만(`if: github.ref == 'refs/heads/main'`), 이건 Actions를 거칠 때만 막는다. 키를 직접 쓰는 경우까지 막으려면 배포에 쓰는 브랜치만 `origin`에 두거나 `main`에 보호 규칙을 건다.

`--build`는 VM 메모리를 많이 쓴다(4장). 자동 배포도 같은 영향을 받는다.

### 배포 전용 SSH 키 만들기

내 PC에서:

```bash
ssh-keygen -t ed25519 -N '' -C think-todo-deploy -f ./deploy_key
```

- `deploy_key.pub`의 내용을 VM의 `~/.ssh/authorized_keys`에 한 줄로 추가한다. 이때 앞에 `restrict,command="…"`를 붙여 이 키로는 `deploy.sh` 하나만 실행되게 묶는다.

  ```text
  restrict,command="/home/사용자/think-todo/server/scripts/deploy.sh" ssh-ed25519 AAAA... think-todo-deploy
  ```

  `command=`의 경로는 VM에서 저장소를 받은 위치의 `server/scripts/deploy.sh`를 절대 경로로 쓴다(`/home/사용자`는 VM의 사용자 홈으로 바꾼다). `restrict`는 터미널 할당, 포트·에이전트·X11 전달 같은 SSH 부가 기능을 모두 끈다. 접속하면 클라이언트가 무엇을 보내든 `command=`의 스크립트만 실행되고, 클라이언트가 보낸 문자열은 `SSH_ORIGINAL_COMMAND`로 스크립트에 전달된다. `deploy.sh`는 그 값을 SHA로 읽는다. 스크립트에 실행 권한이 있어야 하며(`git`이 기록한 권한 그대로 받아진다), 이 줄을 넣은 뒤에는 이 키로 일반 셸 로그인이 되지 않는다.

- `deploy_key`(비밀키)의 전체 내용은 아래 `DEPLOY_SSH_KEY` 값으로 쓴다. 등록한 뒤 PC의 두 파일을 지운다.

VM의 호스트 키는 PC에서 가져온다. 가져온 지문이 VM에서 `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`로 본 지문과 같은지 확인한다. 여기에 쓰는 주소는 아래 `DEPLOY_HOST`에 넣을 값과 글자까지 똑같아야 한다(도메인이면 도메인, IP면 IP). 다르면 Actions의 SSH가 호스트 키를 확인하지 못해 첫 실행에서 실패한다.

```bash
ssh-keyscan -t ed25519 <VM 주소>
```

### 저장소에 등록할 Secrets

GitHub 저장소의 Settings, Secrets and variables, Actions에 추가한다.

| 이름                 | 값                                     |
| -------------------- | -------------------------------------- |
| `DEPLOY_SSH_KEY`     | 위에서 만든 비밀키 파일의 전체 내용    |
| `DEPLOY_KNOWN_HOSTS` | `ssh-keyscan` 출력 한 줄(VM 호스트 키) |
| `DEPLOY_HOST`        | VM의 주소(도메인 또는 IP)              |
| `DEPLOY_USER`        | VM의 SSH 사용자 이름                   |

저장소 경로는 따로 등록하지 않는다. `deploy.sh`가 자기 위치에서 저장소를 찾는다(경로는 `authorized_keys`의 `command=`에 들어 있다).

VM에서 `git fetch origin`이 되어야 한다. 비공개 저장소는 1장의 deploy key로 이미 되어 있어야 한다.

### 켜는 순서와 확인한 것

순서는 이렇다.

1. 배포 키의 공개키를 VM의 `authorized_keys`에 등록한다.
2. 그 키로 손으로 한 번 배포해 본다. `ssh -i 배포키 사용자@주소 <40자리 SHA>`로 부른다. 셸이 열리지 않고 `deploy.sh` 출력만 나오면 맞다.
3. Secrets 4개를 등록한다. `gh secret set 이름 -R 소유자/저장소`로 넣고, 비밀키는 `< 파일`로 넣는다.
4. PC의 키 파일을 지운다.
5. 저장소의 Actions를 켠다.
6. Actions 탭 또는 `gh workflow run deploy --ref main`으로 수동 실행한다.

Secrets가 없는 상태에서 Actions가 켜져 있으면 push마다 deploy 잡이 실패한다. 그래서 Secrets를 넣은 뒤에 켠다.

2026-12-01에 확인했다. 수동 실행이 통과했다(test 잡 57초, deploy 잡 15초). GitHub 러너에서 VM 22번 포트로 SSH가 닿았고, 호스트 키 확인과 `restrict,command=` 강제 실행이 동작했다. `server/` 변경 push로 자동으로 도는 것은 아직 보지 않았다.

`actions/setup-java@v4`가 deprecated라는 경고가 한 번 나왔다. 동작에는 영향이 없다.

## 8. 서버를 띄운 뒤 이력 올리기

투두메이트에서 뽑은 이력을 서버에 한 번 올린다. 절차와 도구는 `tools/todomate/README.md`에 있다. 여기서는 순서만 적는다.

1. 4장까지 끝내서 `https://todo.example.com/api/v1/health`가 `{"status":"ok"}`를 돌려주는 상태에서 시작한다.
2. 먼저 `--dry-run`으로 개수와 형식을 확인한다(서버에 쓰지 않는다).

   ```bash
   python3 tools/todomate/load.py --server https://todo.example.com --dry-run
   ```

3. 이상이 없으면 `--dry-run` 없이 같은 명령을 실행한다. 키(3장의 `APP_API_KEY` 값)는 실행할 때 프롬프트로 묻는다. 인자나 환경 변수로는 받지 않는다. 총 3931건이 500건 이하씩 8번에 나뉘어 올라간다. `--server`에는 경로를 붙이지 않는다.

**로컬 개발 서버에는 올리지 않는다.** 이력은 운영 서버에만 올린다.

`tools/todomate/README.md`의 1단계(받기)와 2단계(변환)를 이미 마쳤다는 전제다. 적재가 중간에 실패하거나 종료 코드 5(서버가 키를 거절), 9가 나왔을 때의 처리도 그 README를 따른다.

## 9. 앱에 서버 주소 넣기

### 주소를 넣기 전에: 기기의 로컬 저장소 비우기

로컬 개발 서버에 한 번이라도 동기화한 기기는 운영 주소를 넣기 전에 저장소를 비운다. 처음 설치한 기기나 서버 주소를 넣은 적이 없는 기기는 건너뛴다.

이유: 앱은 서버에 올린 레코드의 미전송 표시를 지운다. 서버 주소를 바꾸면 받은 위치(`lastPulledSeq`)는 0으로 돌아가 운영 서버의 것을 처음부터 다시 받지만, 미전송 표시는 되살아나지 않는다. 그래서 개발 서버에 이미 올린 레코드는 빈 운영 서버로 올라가지 않고 그 기기에만 남는다. 다른 기기에는 보이지 않고, 서버 백업에도 들어가지 않는다.

비우면 그 기기에만 있던 할 일·루틴·카테고리가 사라진다. 되돌릴 수 없다. todo mate 이력은 8장의 적재로 운영 서버에 올라가 다시 받아지지만, 앱에서 직접 만든 것은 돌아오지 않는다. 남길 것이 있으면 비우기 전에 따로 적어 둔다.

순서는 기기마다 같다: 서버 주소 지우기 → 앱 끄기 → 저장소 비우기 → 앱 켜기 → 아래의 운영 주소·키 입력. 주소를 먼저 지우는 것은, 저장소를 비운 뒤 앱이 켜지면서 아직 떠 있는 개발 서버에서 옛 레코드를 다시 받아 오지 않게 하려는 것이다.

**iOS**: 홈 화면에서 앱을 삭제하고 다시 설치한다. 앱과 위젯이 함께 쓰는 앱 그룹(`group.com.thinkmuk.thinktodo`) 저장소와 설정이 같이 지워진다. 키체인의 키는 앱을 지워도 남을 수 있는데, 서버 주소가 비어 있으면 앱은 동기화하지 않으므로 상관없다.

**맥**: 앱을 휴지통에 넣어도 저장소는 남는다. 앱 설정에서 서버 주소를 지워 저장하고 앱을 완전히 끈 뒤(⌘Q), 저장소 파일을 직접 지운다. 저장소는 서명에 따라 두 곳 중 하나에 있고, 팀 서명으로 바꾼 맥에는 둘 다 있다.

- 팀으로 서명한 빌드: `~/Library/Group Containers/<팀 ID>.com.thinkmuk.thinktodo/ThinkTodo.store`
- 팀 없이 서명한 빌드(옛 위치): `~/Library/Containers/com.thinkmuk.thinktodo/Data/Library/Application Support/ThinkTodo/ThinkTodo.store`

```bash
rm -f ~/Library/Group\ Containers/*.com.thinkmuk.thinktodo/ThinkTodo.store*
```

```bash
rm -f ~/Library/Containers/com.thinkmuk.thinktodo/Data/Library/Application\ Support/ThinkTodo/ThinkTodo.store*
```

`ThinkTodo.store*`는 본 파일과 곁파일(`-wal`, `-shm`)을 함께 지운다. 옛 위치도 지우는 것은, 이전 표식이 없는 상태에서 옛 파일이 남아 있으면 앱이 그것을 그룹 폴더로 다시 옮겨 오기 때문이다. 터미널이 "다른 앱의 데이터에 접근"을 묻는 창을 띄우면 허용해야 지워진다. 설정(알림 시각 등)과 키체인의 키는 건드리지 않는다.

지운 뒤 앱을 켜서 할 일이 비어 있는지 본다. 비어 있으면 아래로 넘어간다. 기기가 여러 대면 모든 기기를 비운 뒤에 첫 기기에 운영 주소를 넣는다. 비우지 않은 기기가 하나라도 운영 서버에 붙으면 그 기기의 미전송 레코드만 올라가 일부만 섞인다.

### 주소와 키 넣기

앱의 설정 화면 서버 섹션에서 서버 주소(`서버 주소` 항목)에 `https://todo.example.com`을 넣는다. 경로나 끝의 `/`는 붙이지 않는다. 키 항목에는 3장의 `APP_API_KEY` 값을 붙여 넣는다(앞뒤 공백은 앱이 뗀다). 저장한 뒤 "연결 확인"을 누른다. 서버에 닿는지와 키가 맞는지를 나눠 알려 준다. "키가 거절됨"이 나오면 서버의 `APP_API_KEY`와 같은 값인지 확인한다. 연결 확인이 성공하고 동기화가 돌면 끝이다.

서버 주소나 키가 비어 있으면 앱은 동기화하지 않고 그 기기 안에서만 동작한다.

## 10. 요청 제한

`/api/v1/health`를 뺀 모든 경로(`/api` 밖의 `/x` 같은 경로도 포함)에는 클라이언트 IP마다 1분에 120회까지만 요청할 수 있다. 넘으면 서버에 닿기 전에 Caddy가 `429 Too Many Requests`(`Retry-After` 헤더 포함)를 돌려준다. 설정은 `server/Caddyfile`의 `rate_limit` 블록이다. 서버 코드에는 카운터가 없다.

- 왜 제한하나: 키는 무작위 32자 이상이라 틀린 키를 찍어 보는 대입은 성립하지 않는다. 이 제한은 막는 장치가 아니라 소음과 서버 부하를 줄이는 용도다.
- 왜 120회/분인가: 쓰는 사람이 한 명이라 정상 사용에서는 닿지 않는다. 평소 동기화는 사용 중 기기당 1분에 한두 번이다. 가장 많은 경우는 받은 위치를 0으로 되돌린 뒤 전체를 다시 받는 것으로, 약 4천 건을 500건씩 받으면 8~9회이고 적재(8장)는 8회다. 모두 계산한 값이고 재 본 값은 아니다.
- 키가 맞든 틀리든, 경로가 무엇이든 요청 전체를 센다(health 제외). 처음에는 `/api/*`만 셌는데, 그러면 `/api` 밖 경로(`/x`)는 제한 없이 서버까지 가서 키가 틀리면 401, 맞으면 404를 돌려받는다. 그 틈을 막으려고 health만 빼고 모두 센다.
- 알려진 빈틈: Caddy의 path 매처는 대소문자를 구분하지 않아 `/API/V1/HEALTH`도 제한에서 빠진다(로컬 시험에서 130번 보내도 429가 없었다). 서버는 대소문자가 다른 경로를 health로 보지 않고 키를 요구한다(서버 테스트가 `/api/v1/Health`로 확인한다). 고치지 않았다.
- 앱은 키가 거절되면(401) 자동 동기화를 멈춘다. 틀린 키로 계속 요청해서 이 제한에 스스로 걸리지 않게 하려는 것이다.
- AAAA 레코드를 만들지 않으므로(2장) IPv6 요청은 오지 않는 것이 정상이다. Caddyfile에는 IPv6를 /64 대역으로 묶는 설정이 있지만 만약을 위한 것이다.
- 카운터는 Caddy 메모리에 있다. Caddy를 재시작하면 0으로 돌아간다.

로컬 시험(2026-12-01, 맥 Docker Desktop, `DOMAIN=http://localhost`)에서 본 것.

`match`를 `not path /api/v1/health` 하나로 바꾼 뒤(Caddy 컨테이너만 따로 띄웠고 `app`은 없어서, 제한을 통과한 요청은 502다):

- `caddy validate`가 통과했다.
- `/x`와 `/api/v1/sync/pull`을 각각 새로 띄운 Caddy에 연달아 보내면 1분 안의 121번째 요청부터 429다(앞의 120번은 502). `/x`의 429에는 `Retry-After`가 붙었다.
- `/api/v1/health`와 `/API/V1/HEALTH`는 130번을 보내도 429가 나오지 않았다.

전체 스택(`db`, `app`, `caddy`)을 띄워 한 시험. `match`를 바꾸기 전에 한 번, 바꾼 뒤에 한 번 했고 결과가 같았다:

- 틀린 키로 `/api/v1/sync/pull`을 연달아 요청하면 1분 안의 121번째 요청부터 429와 `Retry-After`가 나온다(그 앞은 401). 그동안 맞는 키의 요청도 같은 IP라 429다. `/api/v1/health`는 계속 200이다.
- 요청 140여 건을 보낸 뒤 `db`, `app`, `caddy` 로그 전체에서 키 값을 찾았을 때 한 줄도 없었다.

확인할 점: 이 제한은 Caddy가 보는 클라이언트 IP로 센다. Docker의 포트 연결 방식에 따라 Caddy에 실제 클라이언트 IP 대신 Docker 내부 주소가 보이면, 모든 요청이 한 IP로 세어져서 남이 두드린 것 때문에 나까지 막힌다. 배포 뒤 내 PC에서 한 번 요청하고 로그를 본다.

```bash
curl -s https://todo.example.com/api/v1/health > /dev/null
docker compose -f compose.prod.yaml --env-file prod.env logs --tail 5 caddy
```

로그의 `remote_ip`가 내 PC의 공인 IP여야 한다. `172.`로 시작하는 Docker 내부 주소로 나오면 제한이 의도대로 동작하지 않는 것이다. 맥(Docker Desktop)에서 한 로컬 시험에서는 `192.168.65.1`(Docker Desktop의 게이트웨이)이 찍혔다. Linux VM에서는 아직 확인하지 못했다.

## 11. 이 문서로 확인하지 못한 것

2026-12-01 실제 배포에서 확인된 것:

- 실제 VM에서의 HTTPS 인증서 발급: Let's Encrypt 인증서가 발급됐고 http는 308로 https에 넘어간다.
- `.github/workflows/deploy.yml`의 실행: 수동 실행이 통과했다(7장). push로 도는 것은 아래에 남아 있다.
- `deploy.sh`의 실제 실행: `git merge --ff-only`, SSH 접속, `authorized_keys`의 `restrict,command=` 강제 실행, Actions에서의 호출이 모두 동작했다(7장).
- rclone으로 실제 원격 저장소에 올리는 단계: Google Drive에 업로드를 확인했다(5장).
- Linux VM에서 `up -d --build`가 바뀐 것 없이도 매번 교체하는지: `deploy.sh`로 돌렸을 때(`BUILDX_NO_DEFAULT_ATTESTATIONS=1`이 들어간다)는 교체하지 않았다. 컨테이너가 Running으로 유지됐다(4장). 그 값 없이 손으로 돌렸을 때는 보지 않았다.
- 메모리 1GB VM에서 `--build`가 버티는지: 스왑 2GB를 둔 상태에서 버텼다. 시간은 4장에 있다.
- Oracle VM 안 iptables 설정(1장): 설정을 마쳤고 80·443이 밖에서 열렸다.

아직 확인하지 못한 것:

- `BACKUP_PING_URL`로 실제 감시 서비스에 신호를 보내는 단계(5장). 로컬 수신기로만 시험했다.
- Linux VM에서 Caddy가 보는 클라이언트 IP(10장).
- 요청 제한에 걸렸을 때(429) 앱이 어떻게 보이는지. 앱에는 429를 따로 다루는 코드가 없다.
- 3장 "키 바꾸는 절차"의 `app` 재생성 명령. 옵션(`--no-deps`, `--force-recreate`)이 있는 것만 확인했고, 이 구성으로 실행해 보지 않았다.
- Oracle 공인 IP가 정지·재시작에 유지되는지(1장). OCI 문서를 읽은 것이고, 직접 재시작해 확인하지 않았다.
- cron이 실제로 03:17에 돈 결과(5장). 등록(`crontab -l`)까지만 확인했다.
- 실제 Drive에 올라간 덤프로 하는 복원 시험(6장).
- `server/` 변경 push로 자동 배포가 도는 것(7장). 수동 실행만 확인했다.
- 9장 "기기의 로컬 저장소 비우기"의 실제 실행. 저장소 경로는 코드(`SharedStoreLocation`)와 이 맥의 폴더 목록으로 확인했지만, `rm` 명령을 돌려 본 것도, iOS에서 앱 삭제로 앱 그룹 저장소가 지워지는 것을 본 것도 아니다. 비운 뒤 앱이 빈 상태로 켜지는지도 보지 않았다.

## 남긴 것

일부러 이번 범위에 넣지 않은 것이다. 필요해지면 따로 한다.

- 이미지 레지스트리. 지금은 VM에서 직접 빌드한다(4장). 레지스트리에 이미지를 올려 VM이 받기만 하면 VM 메모리 부담과 빌드 시간이 없어지고, 이전 이미지로 되돌리기도 쉬워진다.
- 요청 본문 크기 상한(M5). `Caddyfile`에는 `request_body` 상한이 없다. 서버 쪽 상한은 이 문서에서 확인하지 않았다.
