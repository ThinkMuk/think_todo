package com.thinktodo;

import java.util.List;
import java.util.stream.Collectors;

import org.junit.jupiter.api.BeforeEach;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.resttestclient.autoconfigure.AutoConfigureRestTestClient;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.client.RestTestClient;
import org.testcontainers.postgresql.PostgreSQLContainer;

import com.thinktodo.auth.TokenService;

/**
 * 통합 테스트 공통 베이스. JVM당 PostgreSQL 컨테이너 하나를 공유하고(종료는 Testcontainers가 맡는다),
 * 각 테스트 전에 모든 테이블을 비운다. Docker가 없으면 건너뛰지 않고 실패한다.
 * 계정·비밀키는 환경 변수 대신 테스트 전용 값으로 주입하고, 시계는 {@link MutableClock}으로 바꿔 끼운다.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@AutoConfigureRestTestClient
@Import(TestClockConfig.class)
public abstract class IntegrationTestBase {

	protected static final String TEST_USERNAME = "test-user";
	protected static final String TEST_PASSWORD = "test-password";
	/** HS512 서명 테스트가 가능하도록 64바이트 이상으로 둔다. 테스트 전용 값이다. */
	protected static final String TEST_JWT_SECRET = "think-todo-test-only-jwt-secret-0123456789-abcdefghijklmnopqrstuvwxyz";
	private static final String TEST_PASSWORD_HASH = new BCryptPasswordEncoder(4).encode(TEST_PASSWORD);

	private static final PostgreSQLContainer POSTGRES = new PostgreSQLContainer("postgres:17");

	static {
		POSTGRES.start();
	}

	@DynamicPropertySource
	static void testProperties(DynamicPropertyRegistry registry) {
		registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
		registry.add("spring.datasource.username", POSTGRES::getUsername);
		registry.add("spring.datasource.password", POSTGRES::getPassword);
		registry.add("app.auth.username", () -> TEST_USERNAME);
		registry.add("app.auth.password-hash", () -> TEST_PASSWORD_HASH);
		registry.add("app.auth.jwt-secret", () -> TEST_JWT_SECRET);
	}

	@Autowired
	protected RestTestClient client;

	@Autowired
	protected JdbcClient jdbc;

	@Autowired
	protected MutableClock clock;

	@Autowired
	private TokenService tokenService;

	/** 유효한 액세스 토큰 문자열. 로그인 없이 현재 시계 기준으로 직접 발급한다. */
	protected String accessToken() {
		return tokenService.issueAccessToken(TEST_USERNAME).value();
	}

	@BeforeEach
	void resetClock() {
		clock.reset();
	}

	@BeforeEach
	void truncateAllTables() {
		List<String> tables = jdbc.sql("""
				select tablename from pg_tables
				where schemaname = current_schema() and tablename <> 'flyway_schema_history'
				""")
				.query(String.class)
				.list();
		if (tables.isEmpty()) {
			return;
		}
		String names = tables.stream().map(name -> "\"" + name + "\"").collect(Collectors.joining(", "));
		jdbc.sql("truncate table " + names).update();
	}

}
