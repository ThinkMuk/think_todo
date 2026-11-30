package com.thinktodo.auth;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.time.Clock;
import java.time.Duration;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Base64;
import java.util.HexFormat;

import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwsHeader;
import org.springframework.security.oauth2.jwt.JwtClaimsSet;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtEncoderParameters;
import org.springframework.stereotype.Service;

/** 액세스 토큰(JWT, HS256, 15분)과 리프레시 토큰(무작위 256비트, 60일)을 만든다. 계약 5장. */
@Service
public class TokenService {

	static final Duration ACCESS_TTL = Duration.ofMinutes(15);
	static final Duration REFRESH_TTL = Duration.ofDays(60);
	private static final int REFRESH_TOKEN_BYTES = 32;

	private final JwtEncoder jwtEncoder;
	private final Clock clock;
	private final SecureRandom random = new SecureRandom();

	public TokenService(JwtEncoder jwtEncoder, Clock clock) {
		this.jwtEncoder = jwtEncoder;
		this.clock = clock;
	}

	public record AccessToken(String value, Instant expiresAt) {
	}

	/** {@code value}는 클라이언트에 주는 원문, {@code hash}는 서버에 저장하는 SHA-256 hex다. */
	public record RefreshToken(String value, String hash, Instant expiresAt) {
	}

	public AccessToken issueAccessToken(String subject) {
		// JWT 시각은 초 단위라서, 응답의 accessExpiresAt이 토큰의 exp와 정확히 같도록 초로 맞춰 둔다.
		Instant issuedAt = clock.instant().truncatedTo(ChronoUnit.SECONDS);
		Instant expiresAt = issuedAt.plus(ACCESS_TTL);
		JwtClaimsSet claims = JwtClaimsSet.builder()
				.subject(subject)
				.issuedAt(issuedAt)
				.expiresAt(expiresAt)
				.build();
		JwsHeader header = JwsHeader.with(MacAlgorithm.HS256).build();
		String value = jwtEncoder.encode(JwtEncoderParameters.from(header, claims)).getTokenValue();
		return new AccessToken(value, expiresAt);
	}

	public RefreshToken newRefreshToken(Instant issuedAt) {
		byte[] bytes = new byte[REFRESH_TOKEN_BYTES];
		random.nextBytes(bytes);
		String value = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
		return new RefreshToken(value, hash(value), issuedAt.plus(REFRESH_TTL));
	}

	public static String hash(String refreshToken) {
		try {
			byte[] digest = MessageDigest.getInstance("SHA-256").digest(refreshToken.getBytes(StandardCharsets.UTF_8));
			return HexFormat.of().formatHex(digest);
		}
		catch (NoSuchAlgorithmException e) {
			throw new IllegalStateException("SHA-256을 쓸 수 없다", e);
		}
	}

}
