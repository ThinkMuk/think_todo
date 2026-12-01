package com.thinktodo.auth;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * 서버 키 하나. 환경 변수 {@code APP_API_KEY}에서 온다. 앱과 도구는 이 값을 {@code Authorization: Bearer <키>}로 보낸다.
 * 값이 잘못되면 생성자에서 예외를 던져 기동 단계에서 실패하게 한다.
 * 예외 메시지에는 규칙만 적는다. 값, 걸린 문자, 값의 일부는 넣지 않는다.
 */
@ConfigurationProperties(prefix = "app.auth")
public record ApiKeyProperties(String apiKey) {

	static final int MIN_LENGTH = 32;

	public ApiKeyProperties {
		// 환경 변수가 없으면 application.yml의 ${APP_API_KEY}가 풀리지 않은 채 문자열로 들어올 수 있다
		if (apiKey == null || apiKey.isEmpty() || apiKey.contains("${")) {
			throw new IllegalArgumentException("app.auth.api-key(APP_API_KEY)가 비어 있거나 설정되지 않았다");
		}
		if (apiKey.length() < MIN_LENGTH) {
			throw new IllegalArgumentException("app.auth.api-key(APP_API_KEY)는 " + MIN_LENGTH + "자 이상이어야 한다");
		}
		// HTTP 헤더에 그대로 실리는 값이라 보이는 ASCII(0x21~0x7E)만 허용한다. 조용히 다듬지 않고 거부한다.
		if (!apiKey.chars().allMatch(c -> c >= 0x21 && c <= 0x7E)) {
			throw new IllegalArgumentException(
					"app.auth.api-key(APP_API_KEY)는 보이는 ASCII 문자(0x21~0x7E)만 쓸 수 있다. 공백, 줄바꿈, 한글 등은 안 된다");
		}
	}

	/** 로그와 오류 메시지에 키가 새지 않게 한다. */
	@Override
	public String toString() {
		return "ApiKeyProperties[apiKey=***]";
	}

}
