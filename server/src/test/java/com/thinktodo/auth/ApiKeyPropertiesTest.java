package com.thinktodo.auth;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.boot.WebApplicationType;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.boot.test.context.runner.ApplicationContextRunner;
import org.springframework.boot.test.system.CapturedOutput;
import org.springframework.boot.test.system.OutputCaptureExtension;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.env.MapPropertySource;

/** 환경 변수가 잘못 들어왔을 때 기동 단계에서 실패하는지, 그때 키 값이 어디에도 새지 않는지 확인한다. Docker가 필요 없다. */
@ExtendWith(OutputCaptureExtension.class)
class ApiKeyPropertiesTest {

	/** 32자 이상의 보이는 ASCII. 테스트 전용 가짜 값이다. */
	private static final String VALID_KEY = "unit-test-key-not-a-real-secret-0123456789";

	/** 거절되는 값들. 값마다 눈에 띄는 표지(leakcheck)를 넣어서 메시지에 조각이라도 새면 찾아낸다. */
	private static final List<String> REJECTED_KEYS = List.of(
			"leakcheck-short",
			"leakcheck-with space-" + "x".repeat(32),
			"leakcheck-with\ttab-" + "x".repeat(32),
			"leakcheck-with\nnewline-" + "x".repeat(32),
			"leakcheck-with\rcarriage-return-" + "x".repeat(32),
			"leakcheck-한글-" + "x".repeat(32),
			"leakcheck-café-" + "x".repeat(32),
			"leakcheck-with\u0000nul-" + "x".repeat(32),
			"leakcheck-with\u007fdel-" + "x".repeat(32));

	@Configuration(proxyBeanMethods = false)
	@EnableConfigurationProperties(ApiKeyProperties.class)
	static class Config {
	}

	private final ApplicationContextRunner runner = new ApplicationContextRunner().withUserConfiguration(Config.class);

	/** 공백·줄바꿈이 든 값도 그대로 넣을 수 있게 맵으로 주입한다. */
	private ApplicationContextRunner withKey(String key) {
		return runner.withInitializer(context -> context.getEnvironment().getPropertySources()
				.addFirst(new MapPropertySource("test", Map.of("app.auth.api-key", key))));
	}

	@Test
	void acceptsAKeyOfExactlyTheMinimumLength() {
		String key = "a".repeat(32);

		withKey(key).run(context -> {
			assertThat(context).hasNotFailed();
			assertThat(context.getBean(ApiKeyProperties.class).apiKey()).isEqualTo(key);
		});
		assertThat(new ApiKeyProperties(VALID_KEY).apiKey()).isEqualTo(VALID_KEY);
	}

	@Test
	void acceptsEveryVisibleAsciiCharacter() {
		// 0x21(!)부터 0x7E(~)까지. openssl rand -base64 48이 만드는 +, /, =도 여기에 든다.
		StringBuilder all = new StringBuilder();
		for (char c = 0x21; c <= 0x7E; c++) {
			all.append(c);
		}
		String key = all + "A".repeat(32);

		assertThat(new ApiKeyProperties(key).apiKey()).isEqualTo(key);
	}

	@Test
	void rejectsMissingKey() {
		// 환경 변수가 없으면 application.yml의 ${APP_API_KEY}가 풀리지 않은 채 문자열로 들어올 수 있다
		runner.run(context -> assertThat(context).hasFailed());
		withKey("").run(context -> assertThat(context).hasFailed());
		withKey("${APP_API_KEY}").run(context -> assertThat(context).hasFailed());
		assertThatThrownBy(() -> new ApiKeyProperties(null)).isInstanceOf(IllegalArgumentException.class);
		assertThatThrownBy(() -> new ApiKeyProperties("")).isInstanceOf(IllegalArgumentException.class);
		assertThatThrownBy(() -> new ApiKeyProperties("${APP_API_KEY}")).isInstanceOf(IllegalArgumentException.class);
	}

	@Test
	void rejectsShortKey() {
		String thirtyOne = "a".repeat(31);

		withKey(thirtyOne).run(context -> assertThat(context).hasFailed());
		assertThatThrownBy(() -> new ApiKeyProperties(thirtyOne)).isInstanceOf(IllegalArgumentException.class);
		// 길이는 바이트가 아니라 문자 수다. 한글 11자는 UTF-8로 33바이트지만 키로는 거절된다(비 ASCII).
		assertThatThrownBy(() -> new ApiKeyProperties("가".repeat(11))).isInstanceOf(IllegalArgumentException.class);
	}

	@Test
	void rejectsWhitespace() {
		String padding = "a".repeat(32);

		for (String whitespace : List.of(" ", "\t", "\n", "\r", "\u000b", "\u000c")) {
			for (String key : List.of(padding + whitespace, whitespace + padding, padding + whitespace + padding)) {
				assertThatThrownBy(() -> new ApiKeyProperties(key)).as("공백류 U+%04X", whitespace.codePointAt(0))
						.isInstanceOf(IllegalArgumentException.class);
			}
		}
		// 기동 경로(바인더)에서도 같다. 앞뒤 공백을 조용히 다듬어서 통과시키지 않는다.
		withKey(padding + " ").run(context -> assertThat(context).hasFailed());
		withKey(padding + "\n").run(context -> assertThat(context).hasFailed());
	}

	@Test
	void rejectsNonAsciiAndControlCharacters() {
		String padding = "a".repeat(32);

		for (String bad : List.of("가", "é", "\u0000", "\u001f", "\u007f", "\u0080", "​", "😀")) {
			assertThatThrownBy(() -> new ApiKeyProperties(padding + bad)).as("문자 U+%04X", bad.codePointAt(0))
					.isInstanceOf(IllegalArgumentException.class);
		}
	}

	@Test
	void failureMessageDoesNotContainTheKey() {
		for (String key : REJECTED_KEYS) {
			// 생성자가 던지는 예외
			assertThatThrownBy(() -> new ApiKeyProperties(key))
					.isInstanceOf(IllegalArgumentException.class)
					.satisfies(e -> assertThat(e.getMessage()).doesNotContain("leakcheck").doesNotContain(key));
		}
		// 기동 경로(바인더)가 감싸서 던지는 예외의 원인 사슬 전체
		for (String key : REJECTED_KEYS) {
			withKey(key).run(context -> {
				assertThat(context).hasFailed();
				for (Throwable t = context.getStartupFailure(); t != null; t = t.getCause()) {
					assertThat(String.valueOf(t.getMessage())).as(t.getClass().getName()).doesNotContain("leakcheck");
					assertThat(t.toString()).as(t.getClass().getName()).doesNotContain("leakcheck");
				}
			});
		}
	}

	@Test
	void startupFailureOutputDoesNotContainTheKey(CapturedOutput output) {
		// 실제 기동 경로(SpringApplication)의 실패 분석 보고서까지 확인한다. 보고서가 바인딩된 값을 찍을 수 있다.
		// 값은 명령행 인자로 준다. properties()로 주면 우선순위가 가장 낮아서 application.yml의 ${APP_API_KEY}가
		// 이겨 버리고, 그러면 어떤 값을 넣어도 같은 이유로 실패해서 이 검사가 의미가 없어진다.
		for (String key : REJECTED_KEYS) {
			assertThatThrownBy(() -> new SpringApplicationBuilder(Config.class)
					.web(WebApplicationType.NONE)
					.run("--app.auth.api-key=" + key))
					.isInstanceOf(Exception.class);
		}

		// 양성 대조: 같은 방식으로 띄운 정상 기동은 성공한다(기동 경로 자체가 깨져서 통과한 것이 아님을 보인다)
		new SpringApplicationBuilder(Config.class)
				.web(WebApplicationType.NONE)
				.run("--app.auth.api-key=" + VALID_KEY)
				.close();

		// 실패 보고서가 실제로 출력에 잡혔다. 이게 없으면 아래 검사는 아무것도 못 본 채로 통과할 수 있다.
		assertThat(output.getAll()).contains("APPLICATION FAILED TO START");
		assertThat(output.getAll()).doesNotContain("leakcheck");
	}

	@Test
	void toStringMasksTheKey() {
		ApiKeyProperties properties = new ApiKeyProperties(VALID_KEY);

		assertThat(properties.toString()).isEqualTo("ApiKeyProperties[apiKey=***]");
		assertThat(properties.toString()).doesNotContain(VALID_KEY).doesNotContain("unit-test-key");
		assertThat(List.of(properties).toString()).doesNotContain(VALID_KEY);
	}

}
