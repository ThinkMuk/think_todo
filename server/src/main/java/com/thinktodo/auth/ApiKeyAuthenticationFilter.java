package com.thinktodo.auth;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;

import org.springframework.http.HttpHeaders;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.AuthorityUtils;
import org.springframework.security.core.context.SecurityContext;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.web.filter.OncePerRequestFilter;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

/**
 * {@code Authorization: Bearer <키>}가 서버 키와 같으면 인증 객체를 넣는다. 아니면 아무것도 하지 않는다.
 * 어느 경로를 열고 막을지는 판단하지 않는다(그건 {@link SecurityConfig}의 규칙이다). 거절 응답도 만들지 않는다.
 * 받은 헤더 값은 로그에 남기지 않는다.
 * <p>
 * 빈으로 등록하지 않는다. {@code Filter} 빈은 Boot가 서블릿 필터로도 한 번 더 등록해서 보안 체인 밖에서 먼저 돈다.
 */
final class ApiKeyAuthenticationFilter extends OncePerRequestFilter {

	private static final String BEARER_PREFIX = "Bearer ";

	private final byte[] keyDigest;

	ApiKeyAuthenticationFilter(ApiKeyProperties properties) {
		this.keyDigest = sha256(properties.apiKey());
	}

	@Override
	protected void doFilterInternal(HttpServletRequest request, HttpServletResponse response, FilterChain chain)
			throws ServletException, IOException {
		String header = request.getHeader(HttpHeaders.AUTHORIZATION);
		if (header != null && header.regionMatches(true, 0, BEARER_PREFIX, 0, BEARER_PREFIX.length())
				&& matchesKey(header.substring(BEARER_PREFIX.length()))) {
			SecurityContext context = SecurityContextHolder.createEmptyContext();
			// 인증 객체에 키를 담지 않는다(credentials는 null)
			context.setAuthentication(
					UsernamePasswordAuthenticationToken.authenticated("api-key", null, AuthorityUtils.NO_AUTHORITIES));
			SecurityContextHolder.setContext(context);
		}
		chain.doFilter(request, response);
	}

	/** 받은 값과 키를 각각 해시한 뒤 비교한다. 길이가 달라도 같은 길이(32바이트)끼리 비교하므로 길이가 새지 않는다. */
	private boolean matchesKey(String presented) {
		return MessageDigest.isEqual(sha256(presented), keyDigest);
	}

	/** {@link MessageDigest}는 스레드 안전하지 않아서 호출마다 새로 얻는다. */
	private static byte[] sha256(String value) {
		try {
			return MessageDigest.getInstance("SHA-256").digest(value.getBytes(StandardCharsets.UTF_8));
		}
		catch (NoSuchAlgorithmException e) {
			// 모든 JRE가 SHA-256을 제공한다
			throw new IllegalStateException(e);
		}
	}

}
