package com.thinktodo.auth;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;

import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.logging.LoggingSystem;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.context.ApplicationContext;
import org.springframework.http.HttpHeaders;
import org.springframework.security.core.userdetails.UserDetailsService;

import com.thinktodo.IntegrationTestBase;

/**
 * 기동 로그와 요청 처리 로그에 무엇이 남는지 확인한다.
 * <p>
 * 출력은 컨텍스트가 만들어질 때 찍힌다. 다른 테스트가 같은 설정의 컨텍스트를 먼저 만들어 두면 이 클래스는
 * 캐시된 컨텍스트를 받아서 기동 로그가 하나도 없는 채로 통과하게 된다. 그래서 아래 속성으로 이 클래스만의
 * 컨텍스트를 새로 띄우고, "Started"가 찍혔는지를 양성 대조로 먼저 확인한다.
 */
@SpringBootTest(
		webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT,
		properties = {
				"logtest.own-context=api-key-logging",
				"logging.level.com.thinktodo=TRACE",
				"logging.level.org.springframework.security=TRACE",
				"logging.level.org.springframework.web=DEBUG"
		})
@ExtendWith(OutputCaptureExtension.class)
class ApiKeyLoggingTest extends IntegrationTestBase {

	private static final List<String> RAISED_LOGGERS = List.of("com.thinktodo", "org.springframework.security", "org.springframework.web");

	@Autowired
	private ApplicationContext context;

	/** 로그 수준은 JVM 전체에 남는다. 이 클래스가 올린 수준을 되돌려서 뒤에 도는 테스트의 출력이 TRACE로 넘치지 않게 한다. */
	@AfterAll
	static void resetLogLevels() {
		LoggingSystem system = LoggingSystem.get(ApiKeyLoggingTest.class.getClassLoader());
		RAISED_LOGGERS.forEach(name -> system.setLogLevel(name, null));
	}

	@Test
	void noGeneratedSecurityPasswordIsLogged(CapturedOutput output) {
		// 양성 대조: 기동 로그가 실제로 잡혔다
		assertThat(output.getAll()).contains("Started ApiKeyLoggingTest");

		assertThat(output.getAll()).doesNotContain("Using generated security password");
		assertThat(context.getBeanNamesForType(UserDetailsService.class)).isEmpty();
	}

	@Test
	void theKeyIsNeverLogged(CapturedOutput output) {
		String wrongKey = "leakcheck-wrong-key-0123456789abcdef0123456789";

		client.get().uri("/api/v1/sync/pull?since=0&limit=1")
				.header(HttpHeaders.AUTHORIZATION, bearer()).exchange().expectStatus().isOk();
		client.get().uri("/api/v1/sync/pull?since=0&limit=1")
				.header(HttpHeaders.AUTHORIZATION, "Bearer " + wrongKey).exchange().expectStatus().isUnauthorized();
		client.get().uri("/api/v1/sync/pull?since=0&limit=1").exchange().expectStatus().isUnauthorized();
		client.get().uri("/api/v1/health").exchange().expectStatus().isOk();

		// 양성 대조: 로그가 잡히고 있고, 보안 필터 체인이 TRACE로 동작을 남기고 있다
		assertThat(output.getAll()).contains("Started ApiKeyLoggingTest").contains("/api/v1/sync/pull");

		// 서버 키도, 틀린 키로 받은 값도 로그에 남지 않는다
		assertThat(output.getAll()).doesNotContain(TEST_API_KEY).doesNotContain(wrongKey).doesNotContain("leakcheck");
	}

}
