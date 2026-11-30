package com.thinktodo.auth;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;

import org.junit.jupiter.api.Test;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpMethod;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.client.ExchangeResult;
import org.springframework.test.web.servlet.client.RestTestClient.RequestBodySpec;

import com.thinktodo.IntegrationTestBase;

/** 서버 키 하나로 요청을 확인한다. 거절은 어떤 이유든 본문 없는 같은 401이다. */
class ApiKeyAuthTest extends IntegrationTestBase {

	/** 컨트롤러가 있는 보호 경로. */
	private static final String PROTECTED_PATH = "/api/v1/sync/pull?since=0&limit=1";

	/** 컨트롤러가 없는 경로. 인증이 라우팅보다 앞이라는 것을 확인하는 데 쓴다. */
	private static final String UNKNOWN_PATH = "/api/v1/unmapped";

	private ExchangeResult send(HttpMethod method, String path, String authorization) {
		RequestBodySpec request = client.method(method).uri(path);
		if (authorization != null) {
			request = request.header(HttpHeaders.AUTHORIZATION, authorization);
		}
		return request.contentType(MediaType.APPLICATION_JSON).exchange().returnResult();
	}

	private ExchangeResult get(String path, String authorization) {
		return send(HttpMethod.GET, path, authorization);
	}

	private static void assertBareUnauthorized(ExchangeResult result) {
		assertThat(result.getStatus()).isEqualTo(HttpStatus.UNAUTHORIZED);
		assertThat(result.getResponseBodyContent()).isNullOrEmpty();
		assertThat(result.getResponseHeaders().containsHeader(HttpHeaders.WWW_AUTHENTICATE)).isFalse();
	}

	/** 같은 키의 마지막 글자만 바꾼 값. 길이가 같아서 길이로는 걸러지지 않는다. */
	private static String sameLengthWrongKey() {
		return TEST_API_KEY.substring(0, TEST_API_KEY.length() - 1) + "1";
	}

	@Test
	void correctKeyIsAccepted() {
		ExchangeResult result = get(PROTECTED_PATH, bearer());

		assertThat(result.getStatus()).isEqualTo(HttpStatus.OK);
		assertThat(result.getResponseBodyContent()).isNotEmpty();
	}

	@Test
	void schemeNameIsCaseInsensitive() {
		assertThat(get(PROTECTED_PATH, "bearer " + TEST_API_KEY).getStatus()).isEqualTo(HttpStatus.OK);
		assertThat(get(PROTECTED_PATH, "BEARER " + TEST_API_KEY).getStatus()).isEqualTo(HttpStatus.OK);
	}

	@Test
	void missingHeaderReturns401() {
		assertBareUnauthorized(get(PROTECTED_PATH, null));
		assertBareUnauthorized(send(HttpMethod.POST, "/api/v1/sync/push", null));
	}

	@Test
	void wrongKeyReturns401() {
		// 대조군: 같은 요청에 맞는 키를 실으면 통과한다
		assertThat(get(PROTECTED_PATH, bearer()).getStatus()).isEqualTo(HttpStatus.OK);

		assertBareUnauthorized(get(PROTECTED_PATH, "Bearer " + sameLengthWrongKey()));
		assertBareUnauthorized(get(PROTECTED_PATH, "Bearer wrong-key"));
		assertBareUnauthorized(get(PROTECTED_PATH, "Bearer "));
		assertBareUnauthorized(get(PROTECTED_PATH, "Bearer"));
		assertBareUnauthorized(get(PROTECTED_PATH, "Bearer  " + TEST_API_KEY));
		assertBareUnauthorized(send(HttpMethod.POST, "/api/v1/sync/push", "Bearer wrong-key"));
	}

	@Test
	void wrongSchemeReturns401() {
		assertBareUnauthorized(get(PROTECTED_PATH, "Basic " + TEST_API_KEY));
		assertBareUnauthorized(get(PROTECTED_PATH, "Token " + TEST_API_KEY));
		assertBareUnauthorized(get(PROTECTED_PATH, TEST_API_KEY));
		assertBareUnauthorized(get(PROTECTED_PATH, "Bearer" + TEST_API_KEY));
		// 맞는 키라도 Authorization 헤더가 아닌 곳에 실으면 받지 않는다
		ExchangeResult inOtherHeader = client.get().uri(PROTECTED_PATH)
				.header("X-Api-Key", TEST_API_KEY)
				.exchange().returnResult();
		assertBareUnauthorized(inOtherHeader);
		ExchangeResult inQuery = client.get().uri(PROTECTED_PATH + "&apiKey=" + TEST_API_KEY)
				.exchange().returnResult();
		assertBareUnauthorized(inQuery);
	}

	@Test
	void keyPrefixOrLongerKeyReturns401() {
		// 키의 앞부분만: 1자부터 키보다 1자 짧은 것까지 전부
		for (int length = 1; length < TEST_API_KEY.length(); length++) {
			assertBareUnauthorized(get(PROTECTED_PATH, "Bearer " + TEST_API_KEY.substring(0, length)));
		}
		// 키보다 긴 값: 키 뒤에 붙인 것, 키를 두 번 이은 것, 아주 긴 것
		assertBareUnauthorized(get(PROTECTED_PATH, bearer() + "0"));
		assertBareUnauthorized(get(PROTECTED_PATH, bearer() + TEST_API_KEY));
		assertBareUnauthorized(get(PROTECTED_PATH, "Bearer " + "x".repeat(4000)));
	}

	@Test
	void all401ResponsesAreIdentical() {
		Map<String, ExchangeResult> rejected = new LinkedHashMap<>();
		rejected.put("헤더 없음", get(PROTECTED_PATH, null));
		rejected.put("스킴 틀림(Basic)", get(PROTECTED_PATH, "Basic " + TEST_API_KEY));
		rejected.put("스킴 없음", get(PROTECTED_PATH, TEST_API_KEY));
		rejected.put("키 틀림(같은 길이)", get(PROTECTED_PATH, "Bearer " + sameLengthWrongKey()));
		rejected.put("키 틀림(짧음)", get(PROTECTED_PATH, "Bearer wrong-key"));
		rejected.put("토큰 비어 있음", get(PROTECTED_PATH, "Bearer "));
		rejected.put("키의 앞부분", get(PROTECTED_PATH, "Bearer " + TEST_API_KEY.substring(0, TEST_API_KEY.length() - 1)));
		rejected.put("키보다 긴 값", get(PROTECTED_PATH, bearer() + "0"));
		rejected.put("아주 긴 값", get(PROTECTED_PATH, "Bearer " + "x".repeat(4000)));
		rejected.put("없는 경로, 헤더 없음", get(UNKNOWN_PATH, null));
		rejected.put("없는 경로, 키 틀림", get(UNKNOWN_PATH, "Bearer wrong-key"));
		rejected.put("health와 닮은 경로", get("/api/v1/health/x", null));

		ExchangeResult reference = rejected.get("헤더 없음");
		assertBareUnauthorized(reference);
		List<String> differences = new ArrayList<>();
		rejected.forEach((label, result) -> {
			assertBareUnauthorized(result);
			if (!comparable(result).equals(comparable(reference))) {
				differences.add(label + ": " + comparable(result) + " != " + comparable(reference));
			}
		});
		// 상태·본문·헤더가 서로 같다. 시각을 싣는 Date 헤더만 요청마다 달라서 뺀다.
		assertThat(differences).isEmpty();
		assertThat(comparable(reference)).doesNotContainKey("WWW-Authenticate");
	}

	/** 상태, 본문 길이와 내용, 헤더(Date 제외, 이름은 대소문자 무시)를 한 값으로 모은다. */
	private static Map<String, Object> comparable(ExchangeResult result) {
		Map<String, List<String>> headers = new TreeMap<>(String.CASE_INSENSITIVE_ORDER);
		result.getResponseHeaders().forEach(headers::put);
		headers.remove(HttpHeaders.DATE);
		Map<String, Object> view = new TreeMap<>(String.CASE_INSENSITIVE_ORDER);
		view.put("status", result.getStatus().value());
		byte[] body = result.getResponseBodyContent();
		view.put("body", body == null ? "" : new String(body, java.nio.charset.StandardCharsets.UTF_8));
		view.putAll(headers);
		return view;
	}

	@Test
	void healthNeedsNoKey() {
		ExchangeResult withoutKey = get("/api/v1/health", null);

		assertThat(withoutKey.getStatus()).isEqualTo(HttpStatus.OK);
		assertThat(new String(withoutKey.getResponseBodyContent(), java.nio.charset.StandardCharsets.UTF_8))
				.isEqualTo("{\"status\":\"ok\"}");
		// 틀린 키나 엉뚱한 헤더를 달고 와도 health는 열려 있다
		assertThat(get("/api/v1/health", "Bearer wrong-key").getStatus()).isEqualTo(HttpStatus.OK);
		assertThat(get("/api/v1/health", "Basic abc").getStatus()).isEqualTo(HttpStatus.OK);
		assertThat(get("/api/v1/health", bearer()).getStatus()).isEqualTo(HttpStatus.OK);
	}

	@Test
	void unknownPathWithoutKeyReturns401() {
		for (HttpMethod method : List.of(HttpMethod.GET, HttpMethod.POST, HttpMethod.PUT, HttpMethod.DELETE)) {
			assertBareUnauthorized(send(method, UNKNOWN_PATH, null));
			assertBareUnauthorized(send(method, UNKNOWN_PATH, "Bearer wrong-key"));
		}
		// 열린 경로와 닮았을 뿐인 경로는 열려 있지 않다
		for (String path : List.of("/api/v1/health/", "/api/v1/health/x", "/api/v1/Health", "/api/v1/healthz",
				"/api/v1/health.json", "/api/v1", "/", "/error", "/actuator/health")) {
			assertBareUnauthorized(get(path, null));
		}
	}

	@Test
	void validKeyOnUnknownPathReturns404() {
		// 오류 디스패치(/error)까지 인증에 걸리면 맞는 키로 보낸 404도 401로 덮인다
		assertThat(get(UNKNOWN_PATH, bearer()).getStatus()).isEqualTo(HttpStatus.NOT_FOUND);
	}

	@Test
	void removedAuthEndpointsAreGone() {
		for (String path : List.of("/api/v1/auth/login", "/api/v1/auth/refresh")) {
			// 키가 없으면 없는 경로도 다른 경로와 똑같이 401이다
			assertBareUnauthorized(send(HttpMethod.POST, path, null));
			// 맞는 키를 실어도 처리할 곳이 없다
			assertThat(send(HttpMethod.POST, path, bearer()).getStatus()).isEqualTo(HttpStatus.NOT_FOUND);
		}
	}

}
