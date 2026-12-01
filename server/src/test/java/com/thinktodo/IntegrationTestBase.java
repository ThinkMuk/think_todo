package com.thinktodo;

import java.util.List;
import java.util.stream.Collectors;

import org.junit.jupiter.api.BeforeEach;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.resttestclient.autoconfigure.AutoConfigureRestTestClient;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.test.context.DynamicPropertyRegistry;
import org.springframework.test.context.DynamicPropertySource;
import org.springframework.test.web.servlet.client.RestTestClient;
import org.testcontainers.postgresql.PostgreSQLContainer;

/**
 * 통합 테스트 공통 베이스. JVM당 PostgreSQL 컨테이너 하나를 공유하고(종료는 Testcontainers가 맡는다),
 * 각 테스트 전에 모든 테이블을 비운다. Docker가 없으면 건너뛰지 않고 실패한다.
 * 서버 키는 환경 변수 대신 테스트 전용 가짜 값으로 주입한다.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@AutoConfigureRestTestClient
public abstract class IntegrationTestBase {

	/** 테스트 전용 가짜 키다. 32자 이상, 보이는 ASCII만. */
	protected static final String TEST_API_KEY = "test-api-key-not-a-real-secret-0000000000";

	private static final PostgreSQLContainer POSTGRES = new PostgreSQLContainer("postgres:17");

	static {
		POSTGRES.start();
	}

	@DynamicPropertySource
	static void testProperties(DynamicPropertyRegistry registry) {
		registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
		registry.add("spring.datasource.username", POSTGRES::getUsername);
		registry.add("spring.datasource.password", POSTGRES::getPassword);
		registry.add("app.auth.api-key", () -> TEST_API_KEY);
	}

	@Autowired
	protected RestTestClient client;

	@Autowired
	protected JdbcClient jdbc;

	/** 맞는 키를 실은 {@code Authorization} 헤더 값. */
	protected String bearer() {
		return "Bearer " + TEST_API_KEY;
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
