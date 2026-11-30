package com.thinktodo;

import org.springframework.boot.test.context.TestConfiguration;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Primary;

/**
 * 운영의 {@code Clock} 빈 대신 {@link MutableClock}을 주입한다. 빈 이름을 다르게 두어 빈 덮어쓰기 없이 {@code @Primary}로 우선시킨다.
 */
@TestConfiguration(proxyBeanMethods = false)
public class TestClockConfig {

	@Bean
	@Primary
	MutableClock testClock() {
		return new MutableClock();
	}

}
