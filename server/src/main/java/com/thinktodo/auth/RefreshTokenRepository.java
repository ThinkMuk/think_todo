package com.thinktodo.auth;

import java.time.Instant;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;

import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

/** 리프레시 토큰은 SHA-256 해시(hex)만 저장한다. 시각은 호출자가 시계 빈에서 읽어 넘긴다. */
@Repository
public class RefreshTokenRepository {

	private final JdbcClient jdbc;

	public RefreshTokenRepository(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	public void insert(String tokenHash, Instant expiresAt, Instant createdAt) {
		jdbc.sql("""
				insert into refresh_tokens (token_hash, expires_at, created_at)
				values (:tokenHash, :expiresAt, :createdAt)
				""")
				.param("tokenHash", tokenHash)
				.param("expiresAt", utc(expiresAt))
				.param("createdAt", utc(createdAt))
				.update();
	}

	/** 만료되지 않은 토큰을 한 번에 삭제한다. 삭제된 행이 있을 때만 true라서 같은 토큰을 동시에 두 번 쓸 수 없다. */
	public boolean consume(String tokenHash, Instant now) {
		return jdbc.sql("delete from refresh_tokens where token_hash = :tokenHash and expires_at > :now")
				.param("tokenHash", tokenHash)
				.param("now", utc(now))
				.update() == 1;
	}

	public int deleteExpired(Instant now) {
		return jdbc.sql("delete from refresh_tokens where expires_at <= :now")
				.param("now", utc(now))
				.update();
	}

	private static OffsetDateTime utc(Instant instant) {
		return OffsetDateTime.ofInstant(instant, ZoneOffset.UTC);
	}

}
