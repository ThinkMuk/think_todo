package com.thinktodo.common;

import org.junit.jupiter.api.Test;
import org.springframework.http.MediaType;

import com.thinktodo.IntegrationTestBase;

class HealthControllerTest extends IntegrationTestBase {

	@Test
	void healthReturnsOk() {
		client.get().uri("/api/v1/health")
				.exchange()
				.expectStatus().isOk()
				.expectHeader().contentTypeCompatibleWith(MediaType.APPLICATION_JSON)
				.expectBody(String.class).isEqualTo("{\"status\":\"ok\"}");
	}

}
