package com.thinktodo.auth;

import java.nio.charset.StandardCharsets;
import java.util.regex.Pattern;

import javax.crypto.SecretKey;
import javax.crypto.spec.SecretKeySpec;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * 계정 하나와 JWT 비밀키. 환경 변수 {@code APP_USERNAME}, {@code APP_PASSWORD_HASH}(bcrypt), {@code JWT_SECRET}에서 온다.
 * 값이 잘못되면 생성자에서 예외를 던져 기동 단계에서 실패하게 한다.
 */
@ConfigurationProperties(prefix = "app.auth")
public record AuthProperties(String username, String passwordHash, String jwtSecret) {

	/** HS256 키는 해시 길이(256비트)보다 짧으면 안 된다. */
	static final int MIN_JWT_SECRET_BYTES = 32;

	private static final Pattern BCRYPT_HASH = Pattern.compile("\\$2[aby]\\$\\d{2}\\$[./A-Za-z0-9]{53}");

	public AuthProperties {
		// 환경 변수가 없으면 application.yml의 ${APP_USERNAME}이 풀리지 않은 채 문자열로 들어올 수 있다.
		// 해시와 비밀키는 형식·길이 검사에서 걸러지지만 아이디는 걸리지 않아서 따로 막는다.
		if (username == null || username.isBlank() || username.contains("${")) {
			throw new IllegalArgumentException("app.auth.username(APP_USERNAME)이 비어 있거나 설정되지 않았다");
		}
		if (passwordHash == null || !BCRYPT_HASH.matcher(passwordHash).matches()) {
			throw new IllegalArgumentException("app.auth.password-hash(APP_PASSWORD_HASH)가 bcrypt 해시 형식이 아니다");
		}
		if (jwtSecret == null || jwtSecret.getBytes(StandardCharsets.UTF_8).length < MIN_JWT_SECRET_BYTES) {
			throw new IllegalArgumentException(
					"app.auth.jwt-secret(JWT_SECRET)은 UTF-8 기준 " + MIN_JWT_SECRET_BYTES + "바이트 이상이어야 한다");
		}
	}

	public SecretKey jwtSecretKey() {
		return new SecretKeySpec(jwtSecret.getBytes(StandardCharsets.UTF_8), "HmacSHA256");
	}

	/** 로그와 오류 메시지에 비밀값이 새지 않게 한다. */
	@Override
	public String toString() {
		return "AuthProperties[username=" + username + ", passwordHash=***, jwtSecret=***]";
	}

}
