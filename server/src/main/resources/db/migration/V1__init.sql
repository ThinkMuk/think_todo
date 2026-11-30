-- 동기화 레코드 4종(계약 2장). categoryId, routineId에는 외래 키를 걸지 않는다.
-- 참조 대상이 아직 안 올라왔거나 삭제된 상태로도 레코드가 도착할 수 있다.
-- server_seq는 네 테이블이 함께 쓰는 변경 번호다. 값은 병합이 적용될 때 nextval('server_seq')로 직접 매긴다.

create sequence server_seq;

create table categories (
    id          uuid primary key,
    created_at  timestamptz(3) not null,
    updated_at  timestamptz(3) not null,
    deleted_at  timestamptz(3),
    server_seq  bigint not null,
    name        text not null,
    color       text not null,
    sort_order  integer not null
);
create index idx_categories_server_seq on categories (server_seq);

create table todos (
    id           uuid primary key,
    created_at   timestamptz(3) not null,
    updated_at   timestamptz(3) not null,
    deleted_at   timestamptz(3),
    server_seq   bigint not null,
    date         date not null,
    title        text not null,
    memo         text,
    category_id  uuid,
    is_done      boolean not null,
    done_at      timestamptz(3),
    sort_order   integer not null,
    routine_id   uuid
);
create index idx_todos_server_seq on todos (server_seq);

create table routines (
    id           uuid primary key,
    created_at   timestamptz(3) not null,
    updated_at   timestamptz(3) not null,
    deleted_at   timestamptz(3),
    server_seq   bigint not null,
    title        text not null,
    memo         text,
    category_id  uuid,
    weekdays     smallint[] not null,
    start_date   date not null,
    sort_order   integer not null,
    is_active    boolean not null
);
create index idx_routines_server_seq on routines (server_seq);

create table routine_skips (
    id          uuid primary key,
    created_at  timestamptz(3) not null,
    updated_at  timestamptz(3) not null,
    deleted_at  timestamptz(3),
    server_seq  bigint not null,
    routine_id  uuid not null,
    date        date not null
);
create index idx_routine_skips_server_seq on routine_skips (server_seq);

-- 리프레시 토큰은 SHA-256 해시만 저장한다(계약 5장).
create table refresh_tokens (
    token_hash  text primary key,
    expires_at  timestamptz not null,
    created_at  timestamptz not null
);
