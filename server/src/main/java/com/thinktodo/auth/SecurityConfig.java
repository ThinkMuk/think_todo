package com.thinktodo.auth;

import java.time.Clock;
import java.time.Duration;

import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpStatus;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configurers.AbstractHttpConfigurer;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtEncoder;
import org.springframework.security.oauth2.jwt.JwtTimestampValidator;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;
import org.springframework.security.oauth2.jwt.NimbusJwtEncoder;
import org.springframework.security.oauth2.server.resource.web.BearerTokenResolver;
import org.springframework.security.oauth2.server.resource.web.DefaultBearerTokenResolver;
import org.springframework.security.web.AuthenticationEntryPoint;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.authentication.HttpStatusEntryPoint;
import org.springframework.security.web.servlet.util.matcher.PathPatternRequestMatcher;
import org.springframework.security.web.util.matcher.OrRequestMatcher;
import org.springframework.security.web.util.matcher.RequestMatcher;

import com.nimbusds.jose.jwk.source.ImmutableSecret;

import jakarta.servlet.DispatcherType;

/**
 * 무상태 Bearer(JWT) 인증. {@code /api/v1/health}와 {@code /api/v1/auth/**}만 열려 있고 나머지는 모두 토큰이 필요하다.
 * 인증 실패는 로그인 리다이렉트도 Basic 챌린지도 아닌, 본문 없는 401이다.
 */
@Configuration(proxyBeanMethods = false)
@EnableConfigurationProperties(AuthProperties.class)
public class SecurityConfig {

	private static final RequestMatcher PUBLIC_PATHS = new OrRequestMatcher(
			PathPatternRequestMatcher.pathPattern("/api/v1/health"),
			PathPatternRequestMatcher.pathPattern("/api/v1/auth/**"));

	@Bean
	PasswordEncoder passwordEncoder() {
		return new BCryptPasswordEncoder();
	}

	@Bean
	JwtEncoder jwtEncoder(AuthProperties properties) {
		return new NimbusJwtEncoder(new ImmutableSecret<>(properties.jwtSecretKey()));
	}

	/** 알고리즘은 HS256으로 고정한다. 만료는 주입된 시계로, 오차 허용 없이 판단한다. */
	@Bean
	JwtDecoder jwtDecoder(AuthProperties properties, Clock clock) {
		NimbusJwtDecoder decoder = NimbusJwtDecoder.withSecretKey(properties.jwtSecretKey())
				.macAlgorithm(MacAlgorithm.HS256)
				.build();
		JwtTimestampValidator timestampValidator = new JwtTimestampValidator(Duration.ZERO);
		timestampValidator.setClock(clock);
		decoder.setJwtValidator(timestampValidator);
		return decoder;
	}

	@Bean
	SecurityFilterChain securityFilterChain(HttpSecurity http, JwtDecoder jwtDecoder) throws Exception {
		AuthenticationEntryPoint unauthorized = new HttpStatusEntryPoint(HttpStatus.UNAUTHORIZED);
		BearerTokenResolver defaultResolver = new DefaultBearerTokenResolver();
		// 열린 경로에서는 Authorization 헤더를 읽지 않는다. 클라이언트는 만료된 액세스 토큰을 단 채로
		// 리프레시를 부를 수 있고, 그때 토큰 검증이 먼저 401을 내면 안 된다.
		BearerTokenResolver resolver = request -> PUBLIC_PATHS.matches(request) ? null : defaultResolver.resolve(request);

		http
				.csrf(AbstractHttpConfigurer::disable)
				.formLogin(AbstractHttpConfigurer::disable)
				.httpBasic(AbstractHttpConfigurer::disable)
				.logout(AbstractHttpConfigurer::disable)
				.sessionManagement(session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
				.authorizeHttpRequests(authorize -> authorize
						// 오류 디스패치(/error)까지 인증에 걸리면 400·404 같은 응답이 401로 덮인다
						.dispatcherTypeMatchers(DispatcherType.ERROR).permitAll()
						.requestMatchers(PUBLIC_PATHS).permitAll()
						.anyRequest().authenticated())
				.exceptionHandling(exceptions -> exceptions.authenticationEntryPoint(unauthorized))
				.oauth2ResourceServer(resourceServer -> resourceServer
						.bearerTokenResolver(resolver)
						.authenticationEntryPoint(unauthorized)
						.jwt(jwt -> jwt.decoder(jwtDecoder)));
		return http.build();
	}

}
