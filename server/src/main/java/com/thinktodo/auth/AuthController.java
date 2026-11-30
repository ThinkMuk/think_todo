package com.thinktodo.auth;

import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.Optional;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

/** 계약 5장 {@code POST /auth/login}, {@code POST /auth/refresh}. 실패는 본문 없는 401이다. */
@RestController
@RequestMapping("/api/v1/auth")
public class AuthController {

	/** 계약 1장 시각 형식: UTC, 밀리초 3자리, Z 접미사. 밀리초가 0이어도 자리를 생략하지 않는다. */
	private static final DateTimeFormatter TIMESTAMP = DateTimeFormatter
			.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'")
			.withZone(ZoneOffset.UTC);

	public record LoginRequest(String username, String password) {
	}

	public record RefreshRequest(String refreshToken) {
	}

	public record TokenResponse(String accessToken, String refreshToken, String accessExpiresAt) {
	}

	private final AuthService authService;

	public AuthController(AuthService authService) {
		this.authService = authService;
	}

	@PostMapping("/login")
	public ResponseEntity<TokenResponse> login(@RequestBody LoginRequest request) {
		return respond(authService.login(request.username(), request.password()));
	}

	@PostMapping("/refresh")
	public ResponseEntity<TokenResponse> refresh(@RequestBody RefreshRequest request) {
		return respond(authService.refresh(request.refreshToken()));
	}

	private static ResponseEntity<TokenResponse> respond(Optional<AuthService.Tokens> tokens) {
		return tokens
				.map(t -> ResponseEntity.ok(new TokenResponse(t.accessToken(), t.refreshToken(), format(t.accessExpiresAt()))))
				.orElseGet(() -> ResponseEntity.status(HttpStatus.UNAUTHORIZED).build());
	}

	private static String format(Instant instant) {
		return TIMESTAMP.format(instant);
	}

}
