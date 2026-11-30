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
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@AutoConfigureRestTestClient
public abstract class IntegrationTestBase {

	private static final PostgreSQLContainer POSTGRES = new PostgreSQLContainer("postgres:17");

	static {
		POSTGRES.start();
	}

	@DynamicPropertySource
	static void datasourceProperties(DynamicPropertyRegistry registry) {
		registry.add("spring.datasource.url", POSTGRES::getJdbcUrl);
		registry.add("spring.datasource.username", POSTGRES::getUsername);
		registry.add("spring.datasource.password", POSTGRES::getPassword);
	}

	@Autowired
	protected RestTestClient client;

	@Autowired
	protected JdbcClient jdbc;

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
