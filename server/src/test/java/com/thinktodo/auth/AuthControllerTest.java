package com.thinktodo.auth;

import static java.util.concurrent.TimeUnit.MILLISECONDS;
import static java.util.concurrent.TimeUnit.SECONDS;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.Statement;
import java.time.Duration;
import java.time.Instant;
import java.util.Base64;
import java.util.Date;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeoutException;

import javax.sql.DataSource;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.core.ParameterizedTypeReference;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.client.RestTestClient.ResponseSpec;

import com.nimbusds.jose.JWSAlgorithm;
import com.nimbusds.jose.JWSHeader;
import com.nimbusds.jose.crypto.MACSigner;
import com.nimbusds.jwt.JWTClaimsSet;
import com.nimbusds.jwt.PlainJWT;
import com.nimbusds.jwt.SignedJWT;
import com.thinktodo.IntegrationTestBase;

class AuthControllerTest extends IntegrationTestBase {

	private static final ParameterizedTypeReference<Map<String, String>> STRING_MAP = new ParameterizedTypeReference<>() {
	};

	/** 컨트롤러가 없는 보호 경로. 인증이 라우팅보다 앞이라는 것을 확인하는 데 쓴다. */
	private static final String PROTECTED_PATH = "/api/v1/unmapped";

	@Autowired
	private DataSource dataSource;

	private ResponseSpec postJson(String path, Object body) {
		return client.post().uri(path)
				.contentType(MediaType.APPLICATION_JSON)
				.body(body)
				.exchange();
	}

	private ResponseSpec getWithBearer(String path, String token) {
		return client.get().uri(path)
				.header("Authorization", "Bearer " + token)
				.exchange();
	}

	private ResponseSpec loginRequest(String username, String password) {
		return postJson("/api/v1/auth/login", Map.of("username", username, "password", password));
	}

	private Map<String, String> login() {
		return loginRequest(TEST_USERNAME, TEST_PASSWORD)
				.expectStatus().isOk()
				.expectBody(STRING_MAP).returnResult().getResponseBody();
	}

	private ResponseSpec refreshRequest(String refreshToken) {
		return postJson("/api/v1/auth/refresh", Map.of("refreshToken", refreshToken));
	}

	private Map<String, String> refresh(String refreshToken) {
		return refreshRequest(refreshToken)
				.expectStatus().isOk()
				.expectBody(STRING_MAP).returnResult().getResponseBody();
	}

	private static String sha256Hex(String value) throws Exception {
		return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8)));
	}

	@Test
	void loginWithCorrectPasswordReturnsTokens() {
		Map<String, String> body = loginRequest(TEST_USERNAME, TEST_PASSWORD)
				.expectStatus().isOk()
				.expectHeader().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)
				.expectBody(STRING_MAP).returnResult().getResponseBody();

		assertThat(body).containsOnlyKeys("accessToken", "refreshToken", "accessExpiresAt");
		assertThat(body.get("accessToken")).isNotBlank();
		assertThat(body.get("refreshToken")).isNotBlank();
		// 계약 1장: UTC, 밀리초 3자리, Z 접미사
		assertThat(body.get("accessExpiresAt")).matches("\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}\\.\\d{3}Z");
		Duration untilExpiry = Duration.between(clock.instant(), Instant.parse(body.get("accessExpiresAt")));
		assertThat(untilExpiry).isBetween(Duration.ofMinutes(14), Duration.ofMinutes(16));
	}

	@Test
	void accessTokenIsSignedWithHs256() {
		String accessToken = login().get("accessToken");

		String header = new String(Base64.getUrlDecoder().decode(accessToken.split("\\.")[0]), StandardCharsets.UTF_8);
		assertThat(header).contains("\"alg\":\"HS256\"");
	}

	@Test
	void loginWithWrongPasswordReturns401() {
		loginRequest(TEST_USERNAME, "wrong-password")
				.expectStatus().isUnauthorized()
				.expectBody().isEmpty();
	}

	@Test
	void loginWithWrongUsernameReturns401() {
		loginRequest("someone-else", TEST_PASSWORD)
				.expectStatus().isUnauthorized()
				.expectBody().isEmpty();
	}

	@Test
	void loginWithMissingFieldsReturns401() {
		postJson("/api/v1/auth/login", "{}")
				.expectStatus().isUnauthorized()
				.expectBody().isEmpty();
		postJson("/api/v1/auth/login", "{\"username\":\"" + TEST_USERNAME + "\"}")
				.expectStatus().isUnauthorized();
	}

	@Test
	void loginWithOverlongPasswordReturns401() {
		loginRequest(TEST_USERNAME, "x".repeat(1000))
				.expectStatus().isUnauthorized();
	}

	@Test
	void malformedLoginBodyReturns400() {
		// 오류 디스패치까지 인증에 걸리면 400이 401로 덮인다
		postJson("/api/v1/auth/login", "{not json")
				.expectStatus().isBadRequest();
	}

	@Test
	void protectedEndpointWithoutTokenReturns401() {
		client.get().uri(PROTECTED_PATH)
				.exchange()
				.expectStatus().isUnauthorized()
				.expectHeader().doesNotExist("WWW-Authenticate")
				.expectBody().isEmpty();
	}

	@Test
	void validTokenOnUnknownPathReturns404() {
		getWithBearer(PROTECTED_PATH, accessToken())
				.expectStatus().isNotFound();
	}

	@Test
	void garbageBearerTokenReturns401() {
		getWithBearer(PROTECTED_PATH, "not-a-jwt")
				.expectStatus().isUnauthorized()
				.expectBody().isEmpty();
	}

	@Test
	void tokenSignedWithOtherAlgorithmOrWithoutSignatureReturns401() throws Exception {
		JWTClaimsSet claims = new JWTClaimsSet.Builder()
				.subject(TEST_USERNAME)
				.expirationTime(Date.from(clock.instant().plus(Duration.ofMinutes(10))))
				.build();
		byte[] secret = TEST_JWT_SECRET.getBytes(StandardCharsets.UTF_8);

		// 대조군: 같은 키·같은 클레임을 HS256으로 서명하면 통과한다(없는 경로라 404)
		SignedJWT hs256 = new SignedJWT(new JWSHeader(JWSAlgorithm.HS256), claims);
		hs256.sign(new MACSigner(secret));
		getWithBearer(PROTECTED_PATH, hs256.serialize()).expectStatus().isNotFound();

		SignedJWT hs512 = new SignedJWT(new JWSHeader(JWSAlgorithm.HS512), claims);
		hs512.sign(new MACSigner(secret));
		getWithBearer(PROTECTED_PATH, hs512.serialize()).expectStatus().isUnauthorized();

		getWithBearer(PROTECTED_PATH, new PlainJWT(claims).serialize()).expectStatus().isUnauthorized();

		SignedJWT otherKey = new SignedJWT(new JWSHeader(JWSAlgorithm.HS256), claims);
		otherKey.sign(new MACSigner("another-secret-that-is-at-least-32-bytes-long!".getBytes(StandardCharsets.UTF_8)));
		getWithBearer(PROTECTED_PATH, otherKey.serialize()).expectStatus().isUnauthorized();
	}

	@Test
	void refreshRotatesToken() {
		Map<String, String> first = login();

		Map<String, String> second = refresh(first.get("refreshToken"));

		assertThat(second).containsOnlyKeys("accessToken", "refreshToken", "accessExpiresAt");
		assertThat(second.get("refreshToken")).isNotEqualTo(first.get("refreshToken"));
		getWithBearer(PROTECTED_PATH, second.get("accessToken")).expectStatus().isNotFound();

		// 이전 리프레시 토큰은 무효
		refreshRequest(first.get("refreshToken"))
				.expectStatus().isUnauthorized()
				.expectBody().isEmpty();
		// 새 토큰은 다시 쓸 수 있다
		Map<String, String> third = refresh(second.get("refreshToken"));
		assertThat(third.get("refreshToken")).isNotEqualTo(second.get("refreshToken"));
	}

	@Test
	void concurrentRefreshWithTheSameTokenSucceedsExactlyOnce() throws Exception {
		String refreshToken = login().get("refreshToken");
		ExecutorService executor = Executors.newFixedThreadPool(2);
		try (Connection holder = dataSource.getConnection()) {
			holder.setAutoCommit(false);
			try (Statement statement = holder.createStatement()) {
				// 토큰 행을 쥐어서 두 요청이 모두 delete에서 멈추게 한다. 정말로 겹친 두 요청 중 하나만 이겨야 한다.
				// (select 후 delete로 바꾸면 둘 다 select를 통과하므로, 풀린 뒤 둘 다 200이 되어 이 테스트가 잡는다)
				statement.execute("select 1 from refresh_tokens for update");
			}
			Callable<Integer> refreshStatus = () -> refreshRequest(refreshToken).returnResult().getStatus().value();
			Future<Integer> first = executor.submit(refreshStatus);
			Future<Integer> second = executor.submit(refreshStatus);

			assertThat(waitingDeletes()).as("두 refresh가 모두 행 잠금에서 대기 중").isEqualTo(2);
			assertThatThrownBy(() -> first.get(200, MILLISECONDS)).isInstanceOf(TimeoutException.class);
			assertThatThrownBy(() -> second.get(200, MILLISECONDS)).isInstanceOf(TimeoutException.class);

			holder.commit();
			assertThat(List.of(first.get(10, SECONDS), second.get(10, SECONDS))).containsExactlyInAnyOrder(200, 401);
		}
		finally {
			executor.shutdownNow();
		}

		// 이긴 요청이 새 토큰 하나를 남기고, 진 요청은 아무것도 남기지 않는다
		assertThat(jdbc.sql("select count(*) from refresh_tokens").query(Long.class).single()).isEqualTo(1L);
	}

	/** 행 잠금을 기다리는 refresh_tokens delete 문의 수. 요청 스레드가 잠금에 도달할 때까지 최대 5초 기다린다. */
	private long waitingDeletes() throws InterruptedException {
		long waiting = 0;
		for (int i = 0; i < 100 && waiting < 2; i++) {
			waiting = jdbc.sql("""
					select count(*) from pg_stat_activity
					where wait_event_type = 'Lock' and query like 'delete from refresh_tokens%'
					""").query(Long.class).single();
			if (waiting < 2) {
				Thread.sleep(50);
			}
		}
		return waiting;
	}

	@Test
	void refreshWithUnknownOrMissingTokenReturns401() {
		refreshRequest("never-issued").expectStatus().isUnauthorized().expectBody().isEmpty();
		postJson("/api/v1/auth/refresh", "{}").expectStatus().isUnauthorized();
		postJson("/api/v1/auth/refresh", "{\"refreshToken\":\"\"}").expectStatus().isUnauthorized();
	}

	@Test
	void refreshTokenIsRandom256BitAndStoredOnlyAsSha256Hash() throws Exception {
		String refreshToken = login().get("refreshToken");

		assertThat(Base64.getUrlDecoder().decode(refreshToken)).hasSize(32);
		List<String> stored = jdbc.sql("select token_hash from refresh_tokens").query(String.class).list();
		assertThat(stored).containsExactly(sha256Hex(refreshToken));
	}

	@Test
	void expiredAccessTokenReturns401() {
		String accessToken = login().get("accessToken");
		// 시계를 옮기기 전에는 통과한다(양성 대조)
		getWithBearer(PROTECTED_PATH, accessToken).expectStatus().isNotFound();

		clock.advance(Duration.ofMinutes(16));

		getWithBearer(PROTECTED_PATH, accessToken)
				.expectStatus().isUnauthorized()
				.expectBody().isEmpty();
	}

	@Test
	void accessTokenLifetimeIsFifteenMinutesWithoutClockSkewAllowance() {
		String accessToken = login().get("accessToken");

		clock.advance(Duration.ofMinutes(14).plusSeconds(50));
		getWithBearer(PROTECTED_PATH, accessToken).expectStatus().isNotFound();

		// 기본 오차 허용(60초)이 남아 있으면 15분 10초 뒤에도 통과해 버린다
		clock.advance(Duration.ofSeconds(20));
		getWithBearer(PROTECTED_PATH, accessToken).expectStatus().isUnauthorized();
	}

	@Test
	void refreshTokenIsValidForSixtyDays() {
		String refreshToken = login().get("refreshToken");

		clock.advance(Duration.ofDays(59));

		Map<String, String> renewed = refresh(refreshToken);
		getWithBearer(PROTECTED_PATH, renewed.get("accessToken")).expectStatus().isNotFound();
	}

	@Test
	void expiredRefreshTokenReturns401() {
		String refreshToken = login().get("refreshToken");

		clock.advance(Duration.ofDays(61));

		refreshRequest(refreshToken)
				.expectStatus().isUnauthorized()
				.expectBody().isEmpty();
	}

	@Test
	void expiredRefreshTokensAreCleanedUpOnNextIssue() {
		login();
		clock.advance(Duration.ofDays(61));

		login();

		assertThat(jdbc.sql("select count(*) from refresh_tokens").query(Long.class).single()).isEqualTo(1L);
	}

	@Test
	void staleOrGarbageAuthorizationHeaderDoesNotBlockAuthEndpointsOrHealth() {
		Map<String, String> tokens = login();
		clock.advance(Duration.ofMinutes(16));

		// 만료된 액세스 토큰을 달고 리프레시해도 통과해야 한다(클라이언트가 401 직후 그대로 호출하는 경로)
		client.post().uri("/api/v1/auth/refresh")
				.header("Authorization", "Bearer " + tokens.get("accessToken"))
				.contentType(MediaType.APPLICATION_JSON)
				.body(Map.of("refreshToken", tokens.get("refreshToken")))
				.exchange()
				.expectStatus().isOk();
		client.post().uri("/api/v1/auth/login")
				.header("Authorization", "Bearer garbage")
				.contentType(MediaType.APPLICATION_JSON)
				.body(Map.of("username", TEST_USERNAME, "password", TEST_PASSWORD))
				.exchange()
				.expectStatus().isOk();
		client.get().uri("/api/v1/health")
				.header("Authorization", "Bearer garbage")
				.exchange()
				.expectStatus().isOk();
	}

}
