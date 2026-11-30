package com.thinktodo;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.security.autoconfigure.UserDetailsServiceAutoConfiguration;

/**
 * 사용자 계정이 없는 서버라서 기본 사용자 자동 구성을 끈다. 켜 두면 "Using generated security password"가
 * 로그에 찍히고, 쓰지 않는 계정이 인증 체계에 남는다.
 */
@SpringBootApplication(exclude = UserDetailsServiceAutoConfiguration.class)
public class ThinkTodoApplication {

	public static void main(String[] args) {
		SpringApplication.run(ThinkTodoApplication.class, args);
	}

}
