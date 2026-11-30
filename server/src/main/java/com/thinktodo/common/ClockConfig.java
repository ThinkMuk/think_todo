package com.thinktodo.common;

import java.time.Clock;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/** 시간은 모두 이 빈으로 읽는다(테스트에서 시계를 바꿔 끼울 수 있게). */
@Configuration(proxyBeanMethods = false)
public class ClockConfig {

	@Bean
	Clock clock() {
		return Clock.systemUTC();
	}

}
