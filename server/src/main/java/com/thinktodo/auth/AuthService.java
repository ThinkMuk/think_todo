package com.thinktodo.auth;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.Clock;
import java.time.Instant;
import java.util.Optional;

import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/** 로그인과 리프레시. 실패는 예외 대신 빈 Optional로 알리고, 401로 바꾸는 일은 컨트롤러가 한다. */
@Service
public class AuthService {

	public record Tokens(String accessToken, String refreshToken, Instant accessExpiresAt) {
	}

	private final AuthProperties properties;
	private final PasswordEncoder passwordEncoder;
	private final TokenService tokenService;
	private final RefreshTokenRepository refreshTokens;
	private final Clock clock;

	public AuthService(AuthProperties properties, PasswordEncoder passwordEncoder, TokenService tokenService,
			RefreshTokenRepository refreshTokens, Clock clock) {
		this.properties = properties;
		this.passwordEncoder = passwordEncoder;
		this.tokenService = tokenService;
		this.refreshTokens = refreshTokens;
		this.clock = clock;
	}

	public Optional<Tokens> login(String username, String password) {
		// 아이디가 틀려도 bcrypt를 끝까지 계산해서 응답 시간으로 아이디 존재 여부가 드러나지 않게 한다.
		boolean usernameMatches = constantTimeEquals(properties.username(), username);
		boolean passwordMatches = passwordMatches(password);
		if (!(usernameMatches && passwordMatches)) {
			return Optional.empty();
		}
		return Optional.of(issue());
	}

	/** 쓴 토큰은 같은 트랜잭션에서 지우고 새 토큰을 발급한다. 이미 쓴·만료된·모르는 토큰이면 비어 있다. */
	@Transactional
	public Optional<Tokens> refresh(String refreshToken) {
		if (refreshToken == null || refreshToken.isEmpty()) {
			return Optional.empty();
		}
		if (!refreshTokens.consume(TokenService.hash(refreshToken), clock.instant())) {
			return Optional.empty();
		}
		return Optional.of(issue());
	}

	private Tokens issue() {
		Instant now = clock.instant();
		refreshTokens.deleteExpired(now);
		TokenService.AccessToken access = tokenService.issueAccessToken(properties.username());
		TokenService.RefreshToken refresh = tokenService.newRefreshToken(now);
		refreshTokens.insert(refresh.hash(), refresh.expiresAt(), now);
		return new Tokens(access.value(), refresh.value(), access.expiresAt());
	}

	private boolean passwordMatches(String password) {
		if (password == null) {
			return false;
		}
		try {
			return passwordEncoder.matches(password, properties.passwordHash());
		}
		catch (IllegalArgumentException e) {
			// bcrypt가 받아들이지 않는 입력(예: 72바이트 초과)은 불일치로 본다
			return false;
		}
	}

	private static boolean constantTimeEquals(String expected, String actual) {
		if (actual == null) {
			return false;
		}
		return MessageDigest.isEqual(expected.getBytes(StandardCharsets.UTF_8), actual.getBytes(StandardCharsets.UTF_8));
	}

}
