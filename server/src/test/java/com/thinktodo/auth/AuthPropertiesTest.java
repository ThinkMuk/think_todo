package com.thinktodo.auth;

import static org.assertj.core.api.Assertions.assertThat;

import org.junit.jupiter.api.Test;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;

/** 환경 변수가 잘못 들어왔을 때 기동 단계에서 실패하는지 확인한다. Docker가 필요 없다. */
class AuthPropertiesTest {

	private static final String VALID_HASH = new BCryptPasswordEncoder(4).encode("pw");
	private static final String SECRET_32_BYTES = "0123456789abcdef0123456789abcdef";

	@Configuration(proxyBeanMethods = false)
	@EnableConfigurationProperties(AuthProperties.class)
	static class Config {
	}

	private final ApplicationContextRunner runner = new ApplicationContextRunner().withUserConfiguration(Config.class);

	private ApplicationContextRunner withProps(String username, String hash, String secret) {
		return runner.withPropertyValues(
				"app.auth.username=" + username,
				"app.auth.password-hash=" + hash,
				"app.auth.jwt-secret=" + secret);
	}

	@Test
	void validValuesBind() {
		withProps("me", VALID_HASH, SECRET_32_BYTES).run(context -> {
			assertThat(context).hasNotFailed();
			AuthProperties properties = context.getBean(AuthProperties.class);
			assertThat(properties.username()).isEqualTo("me");
			assertThat(properties.jwtSecretKey().getEncoded()).hasSize(32);
		});
	}

	@Test
	void jwtSecretShorterThan32BytesFailsStartup() {
		withProps("me", VALID_HASH, SECRET_32_BYTES.substring(1)).run(context -> assertThat(context).hasFailed());
	}

	@Test
	void jwtSecretLengthIsMeasuredInUtf8BytesNotCharacters() {
		// 한글 한 글자는 3바이트: 10자 = 30바이트(거부), 11자 = 33바이트(허용)
		withProps("me", VALID_HASH, "가".repeat(10)).run(context -> assertThat(context).hasFailed());
		withProps("me", VALID_HASH, "가".repeat(11)).run(context -> assertThat(context).hasNotFailed());
	}

	@Test
	void missingOrBlankValuesFailStartup() {
		runner.run(context -> assertThat(context).hasFailed());
		withProps("", VALID_HASH, SECRET_32_BYTES).run(context -> assertThat(context).hasFailed());
		withProps("me", "", SECRET_32_BYTES).run(context -> assertThat(context).hasFailed());
	}

	@Test
	void unresolvedPlaceholderUsernameFailsStartup() {
		// 환경 변수가 없으면 application.yml의 ${APP_USERNAME}이 풀리지 않은 채 문자열로 바인딩될 수 있다
		withProps("${APP_USERNAME}", VALID_HASH, SECRET_32_BYTES).run(context -> assertThat(context).hasFailed());
	}

	@Test
	void passwordHashThatIsNotBcryptFailsStartup() {
		// 셸·compose에서 '$'가 치환되어 깨진 해시도 여기서 잡힌다
		withProps("me", "plain-text-password", SECRET_32_BYTES).run(context -> assertThat(context).hasFailed());
		withProps("me", VALID_HASH.replace("$", ""), SECRET_32_BYTES).run(context -> assertThat(context).hasFailed());
	}

	@Test
	void toStringDoesNotLeakSecrets() {
		AuthProperties properties = new AuthProperties("me", VALID_HASH, SECRET_32_BYTES);

		assertThat(properties.toString()).doesNotContain(SECRET_32_BYTES).doesNotContain(VALID_HASH);
	}

}
