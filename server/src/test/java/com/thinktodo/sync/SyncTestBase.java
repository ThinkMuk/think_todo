package com.thinktodo.sync;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.client.RestTestClient.ResponseSpec;

import com.thinktodo.IntegrationTestBase;

import tools.jackson.databind.JsonNode;

/**
 * 동기화 테스트 공통 도구. 요청 본문은 {@link Map}으로 만들어 보낸다. 레코드 클래스에 묶지 않아서
 * 형식이 틀린 값(문자열 불리언, 소수 sortOrder, 빠진 키)도 그대로 보낼 수 있다.
 */
abstract class SyncTestBase extends IntegrationTestBase {

	static final String CREATED = "2026-11-30T01:00:00.000Z";
	static final String T1 = "2026-11-30T05:00:00.000Z";
	static final String T2 = "2026-11-30T05:30:00.000Z";
	static final String T3 = "2026-11-30T06:00:00.000Z";

	/** 테스트마다 같은 id를 쓰도록 번호로 만든 소문자 UUID. */
	static String id(int n) {
		return "00000000-0000-4000-8000-%012d".formatted(n);
	}

	static Map<String, Object> category(String id, String updatedAt) {
		Map<String, Object> record = common(id, updatedAt);
		record.put("name", "카테고리");
		record.put("color", "#F2C94C");
		record.put("sortOrder", 0);
		return record;
	}

	static Map<String, Object> todo(String id, String updatedAt) {
		Map<String, Object> record = common(id, updatedAt);
		record.put("date", "2026-12-01");
		record.put("title", "할 일");
		record.put("memo", null);
		record.put("categoryId", null);
		record.put("isDone", false);
		record.put("doneAt", null);
		record.put("sortOrder", 0);
		record.put("routineId", null);
		return record;
	}

	static Map<String, Object> routine(String id, String updatedAt) {
		Map<String, Object> record = common(id, updatedAt);
		record.put("title", "루틴");
		record.put("memo", null);
		record.put("categoryId", null);
		record.put("weekdays", List.of(1, 2, 3, 4, 5));
		record.put("startDate", "2026-12-01");
		record.put("sortOrder", 0);
		record.put("isActive", true);
		return record;
	}

	static Map<String, Object> routineSkip(String id, String updatedAt) {
		Map<String, Object> record = common(id, updatedAt);
		record.put("routineId", id(900));
		record.put("date", "2026-12-01");
		return record;
	}

	private static Map<String, Object> common(String id, String updatedAt) {
		Map<String, Object> record = new LinkedHashMap<>();
		record.put("id", id);
		record.put("createdAt", CREATED);
		record.put("updatedAt", updatedAt);
		record.put("deletedAt", null);
		return record;
	}

	/** 한 키만 바꾼 복사본. 값이 null이어도 키는 남는다. */
	static Map<String, Object> with(Map<String, Object> record, String key, Object value) {
		Map<String, Object> copy = new LinkedHashMap<>(record);
		copy.put(key, value);
		return copy;
	}

	static Map<String, Object> without(Map<String, Object> record, String key) {
		Map<String, Object> copy = new LinkedHashMap<>(record);
		copy.remove(key);
		return copy;
	}

	/** 네 종류 배열을 모두 채운 push 본문. 안 채운 종류는 빈 배열이다. */
	static final class Changes {

		private final List<Map<String, Object>> categories = new ArrayList<>();
		private final List<Map<String, Object>> todos = new ArrayList<>();
		private final List<Map<String, Object>> routines = new ArrayList<>();
		private final List<Map<String, Object>> routineSkips = new ArrayList<>();

		@SafeVarargs
		final Changes categories(Map<String, Object>... records) {
			categories.addAll(Arrays.asList(records));
			return this;
		}

		@SafeVarargs
		final Changes todos(Map<String, Object>... records) {
			todos.addAll(Arrays.asList(records));
			return this;
		}

		@SafeVarargs
		final Changes routines(Map<String, Object>... records) {
			routines.addAll(Arrays.asList(records));
			return this;
		}

		@SafeVarargs
		final Changes routineSkips(Map<String, Object>... records) {
			routineSkips.addAll(Arrays.asList(records));
			return this;
		}

		Map<String, Object> changes() {
			// 요청 본문의 키 순서가 처리 순서를 바꾸지 못한다는 것을 보이려고 일부러 계약 순서의 반대로 넣는다
			Map<String, Object> changes = new LinkedHashMap<>();
			changes.put("routineSkips", routineSkips);
			changes.put("routines", routines);
			changes.put("todos", todos);
			changes.put("categories", categories);
			return changes;
		}

		Map<String, Object> body() {
			return Map.of("changes", changes());
		}

	}

	static Changes changes() {
		return new Changes();
	}

	ResponseSpec pushRaw(Object body) {
		return client.post().uri("/api/v1/sync/push")
				.header("Authorization", "Bearer " + accessToken())
				.contentType(MediaType.APPLICATION_JSON)
				.body(body)
				.exchange();
	}

	/** 200이어야 하는 push. 응답 본문을 돌려준다. */
	JsonNode push(Changes changes) {
		return pushRaw(changes.body())
				.expectStatus().isOk()
				.expectBody(JsonNode.class).returnResult().getResponseBody();
	}

	ResponseSpec pullRaw(String query) {
		return client.get().uri("/api/v1/sync/pull" + query)
				.header("Authorization", "Bearer " + accessToken())
				.exchange();
	}

	/** 200이어야 하는 pull. {@code query}는 {@code ?since=1&limit=2} 꼴이거나 빈 문자열이다. */
	JsonNode pull(String query) {
		return pullRaw(query)
				.expectStatus().isOk()
				.expectBody(JsonNode.class).returnResult().getResponseBody();
	}

	JsonNode pull(long since, int limit) {
		return pull("?since=" + since + "&limit=" + limit);
	}

	long count(String table) {
		return jdbc.sql("select count(*) from " + table).query(Long.class).single();
	}

	long totalRecords() {
		return count("categories") + count("todos") + count("routines") + count("routine_skips");
	}

	long serverSeqOf(String table, String id) {
		return jdbc.sql("select server_seq from " + table + " where id = cast(:id as uuid)")
				.param("id", id).query(Long.class).single();
	}

	/** 네 테이블 전체에서 가장 큰 server_seq. 레코드가 없으면 0. */
	long maxSeq() {
		return jdbc.sql("""
				select coalesce(max(server_seq), 0) from (
				  select server_seq from categories union all select server_seq from todos
				  union all select server_seq from routines union all select server_seq from routine_skips) s
				""").query(Long.class).single();
	}

	static String error(JsonNode body) {
		return body.get("error").stringValue();
	}

	/** 배열의 각 원소에서 문자열 필드 하나씩을 모은다. */
	static List<String> field(JsonNode array, String key) {
		List<String> values = new ArrayList<>();
		for (JsonNode element : array.values()) {
			values.add(element.get(key).stringValue());
		}
		return values;
	}

	static Set<String> keys(JsonNode object) {
		Set<String> keys = new LinkedHashSet<>();
		for (Map.Entry<String, JsonNode> property : object.properties()) {
			keys.add(property.getKey());
		}
		return keys;
	}

}
