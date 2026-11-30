# 빌드 컨텍스트는 server/ 다(compose.prod.yaml의 caddy.build 참고). Caddyfile을 이미지에 넣는다.
FROM caddy:2.11.9-builder AS builder
# rate_limit 플러그인은 태그가 하나뿐이고 ipv6_prefix는 그보다 새 커밋에서 들어왔다. 그래서 커밋으로 고정한다.
RUN xcaddy build \
    --with github.com/mholt/caddy-ratelimit@5625512f24f6f59d6f64fb3aafe5eecff0b286db

FROM caddy:2.11.9
COPY --from=builder /usr/bin/caddy /usr/bin/caddy
COPY Caddyfile /etc/caddy/Caddyfile
