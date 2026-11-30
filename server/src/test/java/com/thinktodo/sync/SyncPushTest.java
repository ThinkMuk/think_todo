package com.thinktodo.sync;

import static java.util.concurrent.TimeUnit.MILLISECONDS;
import static java.util.concurrent.TimeUnit.SECONDS;
import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import java.sql.Connection;
import java.sql.Statement;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeoutException;
import java.util.stream.Stream;

import javax.sql.DataSource;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.Arguments;
import org.junit.jupiter.params.provider.MethodSource;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.test.web.servlet.client.RestTestClient.ResponseSpec;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;

class SyncPushTest extends SyncTestBase {

	private static final String UPPER_ID = "3F2B8C1E-5A4D-4E6F-9B7A-1C2D3E4F5A6B";
	private static final String LOWER_ID = "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b";

	@Autowired
	private DataSource dataSource;

	@Autowired
	private ObjectMapper objectMapper;

	// --- 병합 ---

	@Test
	void pushNewRecordsApplied() {
		JsonNode response = push(changes()
				.categories(category(id(1), T1))
				.todos(todo(id(2), T1))
				.routines(routine(id(3), T1))
				.routineSkips(routineSkip(id(4), T1)));

		JsonNode results = response.get("results");
		assertThat(field(results, "type")).containsExactly("category", "todo", "routine", "routineSkip");
		assertThat(field(results, "id")).containsExactly(id(1), id(2), id(3), id(4));
		assertThat(field(results, "status")).containsOnly("APPLIED");
		assertThat(response.get("rejected").isArray()).isTrue();
		assertThat(response.get("rejected").size()).isZero();
		assertThat(keys(response)).containsExactly("results", "rejected", "serverSeq");

		assertThat(count("categories")).isEqualTo(1);
		assertThat(count("todos")).isEqualTo(1);
		assertThat(count("routines")).isEqualTo(1);
		assertThat(count("routine_skips")).isEqualTo(1);
		// 네 테이블이 하나의 변경 번호를 나눠 쓰고, 처리 순서대로 커진다
		long category = serverSeqOf("categories", id(1));
		long todo = serverSeqOf("todos", id(2));
		long routine = serverSeqOf("routines", id(3));
		long skip = serverSeqOf("routine_skips", id(4));
		assertThat(List.of(category, todo, routine, skip)).isSorted().doesNotHaveDuplicates();
		assertThat(response.get("serverSeq").longValue()).isEqualTo(skip).isEqualTo(maxSeq());
	}

	@Test
	void resultsAreInContractOrderEvenIfRequestKeysAreReordered() {
		// SyncTestBase.Changes는 JSON 키를 routineSkips → routines → todos → categories 순으로 보낸다
		JsonNode response = push(changes()
				.categories(category(id(2), T1), category(id(1), T1))
				.todos(todo(id(4), T1), todo(id(3), T1))
				.routineSkips(routineSkip(id(5), T1)));

		assertThat(field(response.get("results"), "type"))
				.containsExactly("category", "category", "todo", "todo", "routineSkip");
		assertThat(field(response.get("results"), "id")).containsExactly(id(2), id(1), id(4), id(3), id(5));
	}

	@Test
	void pushOlderUpdateIgnoredAndReturnedInRejected() {
		push(changes().todos(with(todo(id(1), T2), "title", "서버")));
		long seqBefore = serverSeqOf("todos", id(1));

		JsonNode response = push(changes().todos(with(todo(id(1), T1), "title", "옛날")));

		assertThat(field(response.get("results"), "status")).containsExactly("IGNORED");
		JsonNode rejected = response.get("rejected");
		assertThat(rejected.size()).isEqualTo(1);
		JsonNode kept = rejected.get(0);
		assertThat(kept.get("type").stringValue()).isEqualTo("todo");
		assertThat(kept.get("id").stringValue()).isEqualTo(id(1));
		assertThat(kept.get("title").stringValue()).isEqualTo("서버");
		assertThat(kept.get("updatedAt").stringValue()).isEqualTo(T2);
		// 서버 쪽 현재 상태 전체가 키째 온다. 값이 없으면 null이다
		assertThat(keys(kept)).containsExactlyInAnyOrder("id", "createdAt", "updatedAt", "deletedAt", "date", "title",
				"memo", "categoryId", "isDone", "doneAt", "sortOrder", "routineId", "type");
		assertThat(kept.get("memo").isNull()).isTrue();
		assertThat(kept.get("deletedAt").isNull()).isTrue();

		assertThat(jdbc.sql("select title from todos").query(String.class).single()).isEqualTo("서버");
		assertThat(serverSeqOf("todos", id(1))).isEqualTo(seqBefore);
		assertThat(response.get("serverSeq").longValue()).isEqualTo(seqBefore);
	}

	@Test
	void pushNewerUpdateReplacesWholeRecordAndRenewsServerSeq() {
		push(changes().todos(todo(id(1), T1)));
		long seqBefore = serverSeqOf("todos", id(1));
		Map<String, Object> update = todo(id(1), T2);
		update.put("createdAt", "2026-11-30T02:00:00.000Z");
		update.put("date", "2026-12-24");
		update.put("title", "바뀐 제목");
		update.put("memo", "바뀐 메모");
		update.put("categoryId", id(50));
		update.put("isDone", true);
		update.put("doneAt", T2);
		update.put("sortOrder", 7);
		update.put("routineId", id(51));

		JsonNode response = push(changes().todos(update));

		assertThat(field(response.get("results"), "status")).containsExactly("APPLIED");
		assertThat(count("todos")).isEqualTo(1);
		Map<String, Object> row = jdbc.sql("""
				select to_char(created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') as created_at,
				       to_char(date, 'YYYY-MM-DD') as date, title, memo, category_id::text as category_id, is_done,
				       to_char(done_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"') as done_at,
				       sort_order, routine_id::text as routine_id, deleted_at
				from todos
				""").query().singleRow();
		assertThat(row).containsEntry("created_at", "2026-11-30T02:00:00.000Z")
				.containsEntry("date", "2026-12-24")
				.containsEntry("title", "바뀐 제목")
				.containsEntry("memo", "바뀐 메모")
				.containsEntry("category_id", id(50))
				.containsEntry("is_done", true)
				.containsEntry("done_at", T2)
				.containsEntry("sort_order", 7)
				.containsEntry("routine_id", id(51))
				.containsEntry("deleted_at", null);
		assertThat(serverSeqOf("todos", id(1))).isGreaterThan(seqBefore);
		assertThat(response.get("serverSeq").longValue()).isEqualTo(serverSeqOf("todos", id(1)));
	}

	@Test
	void pushSameRecordTwiceIsNoOp() {
		Changes same = changes().todos(todo(id(1), T1));
		JsonNode first = push(same);
		long seq = serverSeqOf("todos", id(1));

		JsonNode second = push(same);

		assertThat(field(first.get("results"), "status")).containsExactly("APPLIED");
		assertThat(field(second.get("results"), "status")).containsExactly("IGNORED");
		assertThat(second.get("serverSeq").longValue()).isEqualTo(first.get("serverSeq").longValue());
		assertThat(serverSeqOf("todos", id(1))).isEqualTo(seq);
		assertThat(count("todos")).isEqualTo(1);
	}

	@Test
	void pushToDeletedRecordIgnored() {
		push(changes().todos(with(with(todo(id(1), T1), "deletedAt", T1), "title", "지워진 것")));
		long seq = serverSeqOf("todos", id(1));

		// 더 늦은 updatedAt으로 되살리려 해도 삭제는 이긴다
		JsonNode response = push(changes().todos(with(todo(id(1), T3), "title", "되살리기")));

		assertThat(field(response.get("results"), "status")).containsExactly("IGNORED");
		JsonNode kept = response.get("rejected").get(0);
		assertThat(kept.get("deletedAt").stringValue()).isEqualTo(T1);
		assertThat(kept.get("title").stringValue()).isEqualTo("지워진 것");
		assertThat(jdbc.sql("select title from todos").query(String.class).single()).isEqualTo("지워진 것");
		assertThat(jdbc.sql("select deleted_at is not null from todos").query(Boolean.class).single()).isTrue();
		assertThat(serverSeqOf("todos", id(1))).isEqualTo(seq);
	}

	@Test
	void pushDeleteWinsOverNewerExisting() {
		push(changes().todos(with(todo(id(1), T3), "title", "살아 있음")));
		long seqBefore = serverSeqOf("todos", id(1));

		// 서버 기록(T3)보다 오래된 삭제(T1)도 이긴다. 3번 규칙은 updatedAt을 비교하지 않는다
		JsonNode response = push(changes().todos(with(with(todo(id(1), T1), "deletedAt", T1), "title", "삭제본")));

		assertThat(field(response.get("results"), "status")).containsExactly("APPLIED");
		assertThat(response.get("rejected").size()).isZero();
		assertThat(jdbc.sql("select title from todos").query(String.class).single()).isEqualTo("삭제본");
		assertThat(jdbc.sql("select deleted_at is not null from todos").query(Boolean.class).single()).isTrue();
		assertThat(serverSeqOf("todos", id(1))).isGreaterThan(seqBefore);
	}

	@Test
	void serverSeqIsRenewedOnlyForAppliedRecordsInAMixedBatch() {
		push(changes().todos(todo(id(1), T2), todo(id(2), T2)));
		long ignoredSeq = serverSeqOf("todos", id(1));
		long untouchedSeq = serverSeqOf("todos", id(2));

		JsonNode response = push(changes().todos(todo(id(1), T1), todo(id(2), T3), todo(id(3), T1)));

		assertThat(field(response.get("results"), "status")).containsExactly("IGNORED", "APPLIED", "APPLIED");
		assertThat(field(response.get("rejected"), "id")).containsExactly(id(1));
		assertThat(serverSeqOf("todos", id(1))).isEqualTo(ignoredSeq);
		assertThat(serverSeqOf("todos", id(2))).isGreaterThan(untouchedSeq);
		assertThat(serverSeqOf("todos", id(3))).isGreaterThan(serverSeqOf("todos", id(2)));
		assertThat(response.get("serverSeq").longValue()).isEqualTo(serverSeqOf("todos", id(3)));
	}

	@Test
	void sameIdTwiceInOneRequestIsMergedInOrder() {
		JsonNode response = push(changes().todos(
				with(todo(id(1), T2), "title", "먼저"),
				with(todo(id(1), T1), "title", "나중에 온 오래된 것")));

		assertThat(field(response.get("results"), "status")).containsExactly("APPLIED", "IGNORED");
		assertThat(field(response.get("rejected"), "title")).containsExactly("먼저");
		assertThat(count("todos")).isEqualTo(1);
	}

	@Test
	void emptyPushReturnsCurrentServerSeq() {
		push(changes().todos(todo(id(1), T1)));

		JsonNode response = push(changes());

		assertThat(response.get("results").size()).isZero();
		assertThat(response.get("rejected").size()).isZero();
		assertThat(response.get("serverSeq").longValue()).isEqualTo(maxSeq());
	}

	@Test
	void emptyPushOnEmptyDatabaseReturnsZero() {
		assertThat(push(changes()).get("serverSeq").longValue()).isZero();
	}

	@Test
	void todoWithUnknownCategoryIdAccepted() {
		// 계약 2장: 참조 대상이 아직 안 올라왔거나 삭제된 상태로도 레코드가 도착할 수 있다
		JsonNode response = push(changes()
				.todos(with(with(todo(id(1), T1), "categoryId", id(777)), "routineId", id(778)))
				.routines(with(routine(id(2), T1), "categoryId", id(779)))
				.routineSkips(with(routineSkip(id(3), T1), "routineId", id(780))));

		assertThat(field(response.get("results"), "status")).containsOnly("APPLIED");
		assertThat(jdbc.sql("select category_id::text || ' ' || routine_id::text from todos").query(String.class).single())
				.isEqualTo(id(777) + " " + id(778));
		assertThat(count("categories")).isZero();
	}

	// --- 형식 검증 ---

	@Test
	void malformedRecordRejectsWholeBatch() {
		push(changes().todos(with(todo(id(1), T1), "title", "원래 제목")));
		long seq = serverSeqOf("todos", id(1));

		// 앞의 두 레코드는 멀쩡하고 마지막 하나만 틀렸다. 병합이 일어났어도 안 되고, 새 레코드가 들어가도 안 된다
		Changes batch = changes()
				.categories(category(id(10), T1))
				.todos(with(todo(id(1), T3), "title", "바뀌면 안 됨"), with(todo(id(2), T1), "title", ""));

		JsonNode body = pushRaw(batch.body())
				.expectStatus().isBadRequest()
				.expectBody(JsonNode.class).returnResult().getResponseBody();

		assertThat(keys(body)).containsExactly("error");
		assertThat(error(body)).contains("todos[1]").contains("title");
		assertThat(totalRecords()).isEqualTo(1);
		assertThat(jdbc.sql("select title from todos").query(String.class).single()).isEqualTo("원래 제목");
		assertThat(serverSeqOf("todos", id(1))).isEqualTo(seq);
	}

	@ParameterizedTest(name = "{0}")
	@MethodSource("invalidRecords")
	void invalidRecordReturns400AndChangesNothing(String label, String arrayKey, Map<String, Object> bad) {
		Map<String, Object> changes = changes()
				.categories(category(id(1), T1))
				.todos(todo(id(2), T1))
				.routines(routine(id(3), T1))
				.routineSkips(routineSkip(id(4), T1))
				.changes();
		appendTo(changes, arrayKey, bad);

		JsonNode body = pushRaw(Map.of("changes", changes))
				.expectStatus().isBadRequest()
				.expectBody(JsonNode.class).returnResult().getResponseBody();

		assertThat(keys(body)).containsExactly("error");
		assertThat(error(body)).as(label).startsWith("changes." + arrayKey + "[1]");
		assertThat(totalRecords()).as("DB는 그대로").isZero();
	}

	@ParameterizedTest(name = "{0}")
	@MethodSource("invalidBodies")
	void invalidStructureReturns400AndChangesNothing(String label, Object body) {
		JsonNode response = pushRaw(body)
				.expectStatus().isBadRequest()
				.expectBody(JsonNode.class).returnResult().getResponseBody();

		assertThat(keys(response)).containsExactly("error");
		assertThat(error(response)).isNotBlank();
		assertThat(totalRecords()).isZero();
	}

	@Test
	void boundaryValuesAreAccepted() {
		Map<String, Object> done = with(with(todo(id(3), T1), "isDone", true), "doneAt", T1);
		JsonNode response = push(changes()
				.categories(
						with(with(category(id(1), T1), "name", "가"), "color", "#000000"),
						with(with(category(id(2), T1), "name", "가".repeat(50)), "sortOrder", Integer.MAX_VALUE))
				.todos(
						done,
						with(with(todo(id(4), T1), "title", "t".repeat(200)), "memo", ""),
						with(with(todo(id(5), T1), "sortOrder", Integer.MIN_VALUE), "date", "2028-02-29"))
				.routines(with(routine(id(6), T1), "weekdays", List.of(1, 2, 3, 4, 5, 6, 7)),
						with(routine(id(7), T1), "weekdays", List.of(7)))
				.routineSkips(routineSkip(id(8), T1)));

		assertThat(field(response.get("results"), "status")).hasSize(8).containsOnly("APPLIED");
	}

	@Test
	void stringLengthIsCountedInUtf16Units() {
		// 앱(Swift)이 1..50, 1..200을 UTF-16 단위로 센다. 이모지 하나는 2단위
		String twentyFiveEmoji = "😀".repeat(25);
		assertThat(twentyFiveEmoji.length()).isEqualTo(50);
		push(changes().categories(with(category(id(1), T1), "name", twentyFiveEmoji)));

		pushRaw(changes().categories(with(category(id(2), T1), "name", "😀".repeat(26))).body())
				.expectStatus().isBadRequest();
		pushRaw(changes().todos(with(todo(id(3), T1), "title", "😀".repeat(101))).body())
				.expectStatus().isBadRequest();
		assertThat(totalRecords()).isEqualTo(1);
	}

	/** 자리표시자. Jackson은 짝 없는 서로게이트를 직렬화하지 못해서, 직렬화한 본문에서 이스케이프 문자열로 바꿔 끼운다. */
	private static final String TEXT_PLACEHOLDER = "@@TEXT@@";

	/** 본문을 만들고 {@code field}의 값만 JSON 이스케이프 원문({@code escaped}, 예: {@code \\uD800})으로 바꿔 보낸다. */
	private ResponseSpec pushWithEscapedText(String arrayKey, String field, String escaped) {
		Changes changes = changes();
		switch (arrayKey) {
			case "categories" -> changes.categories(with(category(id(1), T1), field, TEXT_PLACEHOLDER));
			case "todos" -> changes.todos(with(todo(id(1), T1), field, TEXT_PLACEHOLDER));
			case "routines" -> changes.routines(with(routine(id(1), T1), field, TEXT_PLACEHOLDER));
			default -> throw new IllegalArgumentException(arrayKey);
		}
		return pushRaw(objectMapper.writeValueAsString(changes.body()).replace(TEXT_PLACEHOLDER, escaped));
	}

	@ParameterizedTest(name = "{0}.{1} = {2}")
	@MethodSource("unpairedSurrogates")
	void unpairedSurrogateReturns400AndChangesNothing(String arrayKey, String field, String escaped) {
		JsonNode body = pushWithEscapedText(arrayKey, field, escaped)
				.expectStatus().isBadRequest()
				.expectBody(JsonNode.class).returnResult().getResponseBody();

		assertThat(keys(body)).containsExactly("error");
		assertThat(error(body)).startsWith("changes." + arrayKey + "[0]." + field);
		assertThat(totalRecords()).isZero();
	}

	@Test
	void pairedSurrogateEscapesAreAccepted() {
		pushWithEscapedText("todos", "memo", "\\uD83D\\uDE00").expectStatus().isOk();
		pushWithEscapedText("categories", "name", "\\uD83D\\uDE00x").expectStatus().isOk();

		JsonNode changes = pull("").get("changes");
		assertThat(changes.get("todos").get(0).get("memo").stringValue()).isEqualTo("😀");
		assertThat(changes.get("categories").get(0).get("name").stringValue()).isEqualTo("😀x");
	}

	/** (배열 키, 문자열 필드, JSON 이스케이프 원문). 앞 절반만 남은 high, 뒤 절반만 남은 low, 순서가 뒤집힌 쌍 등. */
	static Stream<Arguments> unpairedSurrogates() {
		List<String[]> fields = List.of(
				new String[] { "categories", "name" },
				new String[] { "todos", "title" },
				new String[] { "todos", "memo" },
				new String[] { "routines", "title" },
				new String[] { "routines", "memo" });
		List<String> texts = List.of(
				"\\uD800",
				"\\uDC00",
				"a\\uD83D",
				"\\uDE00b",
				"\\uD83Dx",
				"\\uDE00\\uD83D",
				"\\uD83D\\uD83D\\uDE00");
		List<Arguments> cases = new ArrayList<>();
		for (String[] field : fields) {
			for (String text : texts) {
				cases.add(Arguments.of(field[0], field[1], text));
			}
		}
		return cases.stream();
	}

	@Test
	void over500RecordsReturns400() {
		Changes tooMany = changes();
		for (int i = 0; i < 300; i++) {
			tooMany.todos(todo(id(i), T1));
		}
		for (int i = 0; i < 201; i++) {
			tooMany.categories(category(id(1000 + i), T1));
		}

		JsonNode body = pushRaw(tooMany.body())
				.expectStatus().isBadRequest()
				.expectBody(JsonNode.class).returnResult().getResponseBody();

		assertThat(error(body)).contains("500");
		assertThat(totalRecords()).isZero();
	}

	@Test
	void exactly500RecordsAcrossTypesAreAccepted() {
		Changes limit = changes();
		for (int i = 0; i < 250; i++) {
			limit.todos(todo(id(i), T1));
			limit.categories(category(id(1000 + i), T1));
		}

		JsonNode response = push(limit);

		assertThat(response.get("results").size()).isEqualTo(500);
		assertThat(totalRecords()).isEqualTo(500);
	}

	@Test
	void malformedJsonReturns400WithErrorBody() {
		JsonNode body = pushRaw("{not json")
				.expectStatus().isBadRequest()
				.expectBody(JsonNode.class).returnResult().getResponseBody();

		assertThat(keys(body)).containsExactly("error");
	}

	// --- 인증과 직렬화 ---

	@Test
	void syncEndpointsRequireAuthentication() {
		client.post().uri("/api/v1/sync/push")
				.contentType(org.springframework.http.MediaType.APPLICATION_JSON)
				.body(changes().body())
				.exchange()
				.expectStatus().isUnauthorized();
		client.get().uri("/api/v1/sync/pull").exchange().expectStatus().isUnauthorized();
	}

	@Test
	void pushWaitsForTheAdvisoryLockAndRunsAfterItIsReleased() throws Exception {
		try (Connection holder = dataSource.getConnection()) {
			holder.setAutoCommit(false);
			try (Statement statement = holder.createStatement()) {
				statement.execute("select pg_advisory_xact_lock(" + SyncRepository.ADVISORY_LOCK_KEY + ")");
			}
			ExecutorService executor = Executors.newSingleThreadExecutor();
			try {
				Future<?> push = executor.submit(() -> push(changes().todos(todo(id(1), T1))));

				assertThatThrownBy(() -> push.get(700, MILLISECONDS)).isInstanceOf(TimeoutException.class);
				assertThat(totalRecords()).isZero();

				holder.commit();
				push.get(10, SECONDS);
				assertThat(count("todos")).isEqualTo(1);
			}
			finally {
				executor.shutdownNow();
			}
		}
	}

	@Test
	void pushRunsInOneTransactionAndHoldsTheLockUntilCommit() throws Exception {
		push(changes().todos(todo(id(1), T1)));
		try (Connection holder = dataSource.getConnection()) {
			holder.setAutoCommit(false);
			try (Statement statement = holder.createStatement()) {
				// 행 잠금으로 id(1)의 upsert를 막는다. id(2)는 그 앞에서 이미 insert된 상태로 머문다
				statement.execute("select 1 from todos where id = '" + id(1) + "' for update");
			}
			ExecutorService executor = Executors.newSingleThreadExecutor();
			try {
				Future<?> push = executor.submit(() -> push(changes().todos(todo(id(2), T1), todo(id(1), T2))));

				assertThatThrownBy(() -> push.get(700, MILLISECONDS)).isInstanceOf(TimeoutException.class);
				// 커밋 전이라서 앞 레코드도 보이지 않고, 권고 잠금은 아직 쥐고 있다
				assertThat(count("todos")).isEqualTo(1);
				assertThat(jdbc.sql("select pg_try_advisory_xact_lock(:key)")
						.param("key", SyncRepository.ADVISORY_LOCK_KEY)
						.query(Boolean.class).single()).isFalse();

				holder.commit();
				push.get(10, SECONDS);
				assertThat(count("todos")).isEqualTo(2);
				assertThat(jdbc.sql("select updated_at = '2026-11-30T05:30:00Z'::timestamptz from todos where id = cast(:id as uuid)")
						.param("id", id(1)).query(Boolean.class).single()).isTrue();
			}
			finally {
				executor.shutdownNow();
			}
		}
	}

	// --- 입력 사례 ---

	@SuppressWarnings("unchecked")
	private static void appendTo(Map<String, Object> changes, String arrayKey, Map<String, Object> record) {
		((List<Map<String, Object>>) changes.get(arrayKey)).add(record);
	}

	/** (설명, 배열 키, 틀린 레코드). 같은 배열에서 두 번째(index 1) 원소가 된다. */
	static Stream<Arguments> invalidRecords() {
		Map<String, Object> category = category(id(100), T1);
		Map<String, Object> todo = todo(id(101), T1);
		Map<String, Object> routine = routine(id(102), T1);
		Map<String, Object> skip = routineSkip(id(103), T1);

		List<Arguments> cases = new ArrayList<>();
		cases.addAll(commonCases("categories", category));
		cases.addAll(commonCases("todos", todo));
		cases.addAll(commonCases("routines", routine));
		cases.addAll(commonCases("routineSkips", skip));

		// category
		cases.add(bad("category name empty", "categories", with(category, "name", "")));
		cases.add(bad("category name 51 chars", "categories", with(category, "name", "n".repeat(51))));
		cases.add(bad("category name null", "categories", with(category, "name", null)));
		cases.add(bad("category name number", "categories", with(category, "name", 5)));
		cases.add(bad("category name NUL", "categories", with(category, "name", "a\u0000b")));
		cases.add(bad("category name missing", "categories", without(category, "name")));
		cases.add(bad("category color lowercase", "categories", with(category, "color", "#f2c94c")));
		cases.add(bad("category color without #", "categories", with(category, "color", "F2C94C")));
		cases.add(bad("category color 5 digits", "categories", with(category, "color", "#F2C94")));
		cases.add(bad("category color 7 digits", "categories", with(category, "color", "#F2C94CC")));
		cases.add(bad("category color non-hex", "categories", with(category, "color", "#GGGGGG")));
		cases.add(bad("category color null", "categories", with(category, "color", null)));
		cases.add(bad("category sortOrder string", "categories", with(category, "sortOrder", "1")));
		cases.add(bad("category sortOrder fraction", "categories", with(category, "sortOrder", 1.5)));
		cases.add(bad("category sortOrder 1.0", "categories", with(category, "sortOrder", 1.0)));
		cases.add(bad("category sortOrder over int", "categories", with(category, "sortOrder", 2147483648L)));
		cases.add(bad("category sortOrder null", "categories", with(category, "sortOrder", null)));
		cases.add(bad("category sortOrder boolean", "categories", with(category, "sortOrder", true)));
		cases.add(bad("category sortOrder missing", "categories", without(category, "sortOrder")));

		// todo
		cases.add(bad("todo date impossible", "todos", with(todo, "date", "2026-02-30")));
		cases.add(bad("todo date month 13", "todos", with(todo, "date", "2026-13-01")));
		cases.add(bad("todo date not padded", "todos", with(todo, "date", "2026-12-1")));
		cases.add(bad("todo date is a timestamp", "todos", with(todo, "date", "2026-12-01T00:00:00.000Z")));
		cases.add(bad("todo date compact", "todos", with(todo, "date", "20261201")));
		cases.add(bad("todo date null", "todos", with(todo, "date", null)));
		cases.add(bad("todo date missing", "todos", without(todo, "date")));
		cases.add(bad("todo date year 0000", "todos", with(todo, "date", "0000-12-01")));
		cases.add(bad("todo doneAt year 0000", "todos",
				with(with(todo, "isDone", true), "doneAt", "0000-11-30T05:04:51.349Z")));
		cases.add(bad("todo title empty", "todos", with(todo, "title", "")));
		cases.add(bad("todo title 201 chars", "todos", with(todo, "title", "t".repeat(201))));
		cases.add(bad("todo title null", "todos", with(todo, "title", null)));
		cases.add(bad("todo title number", "todos", with(todo, "title", 1)));
		cases.add(bad("todo memo number", "todos", with(todo, "memo", 5)));
		cases.add(bad("todo memo missing", "todos", without(todo, "memo")));
		cases.add(bad("todo categoryId uppercase", "todos", with(todo, "categoryId", UPPER_ID)));
		cases.add(bad("todo categoryId garbage", "todos", with(todo, "categoryId", "category")));
		cases.add(bad("todo categoryId missing", "todos", without(todo, "categoryId")));
		cases.add(bad("todo routineId uppercase", "todos", with(todo, "routineId", UPPER_ID)));
		cases.add(bad("todo routineId missing", "todos", without(todo, "routineId")));
		cases.add(bad("todo isDone string", "todos", with(with(todo, "isDone", "true"), "doneAt", T1)));
		cases.add(bad("todo isDone number", "todos", with(todo, "isDone", 0)));
		cases.add(bad("todo isDone null", "todos", with(todo, "isDone", null)));
		cases.add(bad("todo isDone missing", "todos", without(todo, "isDone")));
		cases.add(bad("todo done without doneAt", "todos", with(todo, "isDone", true)));
		cases.add(bad("todo not done with doneAt", "todos", with(todo, "doneAt", T1)));
		cases.add(bad("todo doneAt bad format", "todos",
				with(with(todo, "isDone", true), "doneAt", "2026-11-30T05:04:51Z")));
		cases.add(bad("todo doneAt missing", "todos", without(todo, "doneAt")));
		cases.add(bad("todo sortOrder string", "todos", with(todo, "sortOrder", "0")));
		cases.add(bad("todo sortOrder fraction", "todos", with(todo, "sortOrder", 0.5)));
		cases.add(bad("todo sortOrder missing", "todos", without(todo, "sortOrder")));

		// routine
		cases.add(bad("routine title empty", "routines", with(routine, "title", "")));
		cases.add(bad("routine title 201 chars", "routines", with(routine, "title", "t".repeat(201))));
		cases.add(bad("routine memo number", "routines", with(routine, "memo", false)));
		cases.add(bad("routine categoryId garbage", "routines", with(routine, "categoryId", "x")));
		cases.add(bad("routine weekdays empty", "routines", with(routine, "weekdays", List.of())));
		cases.add(bad("routine weekdays descending", "routines", with(routine, "weekdays", List.of(2, 1))));
		cases.add(bad("routine weekdays duplicate", "routines", with(routine, "weekdays", List.of(1, 1))));
		cases.add(bad("routine weekdays zero", "routines", with(routine, "weekdays", List.of(0, 1))));
		cases.add(bad("routine weekdays eight", "routines", with(routine, "weekdays", List.of(1, 8))));
		cases.add(bad("routine weekdays negative", "routines", with(routine, "weekdays", List.of(-1, 1))));
		cases.add(bad("routine weekdays strings", "routines", with(routine, "weekdays", List.of("1", "2"))));
		cases.add(bad("routine weekdays fraction", "routines", with(routine, "weekdays", List.of(1.5))));
		cases.add(bad("routine weekdays null element", "routines", with(routine, "weekdays", java.util.Arrays.asList(1, null))));
		cases.add(bad("routine weekdays not an array", "routines", with(routine, "weekdays", "1,2")));
		cases.add(bad("routine weekdays null", "routines", with(routine, "weekdays", null)));
		cases.add(bad("routine weekdays missing", "routines", without(routine, "weekdays")));
		cases.add(bad("routine startDate impossible", "routines", with(routine, "startDate", "2026-02-29")));
		cases.add(bad("routine startDate null", "routines", with(routine, "startDate", null)));
		cases.add(bad("routine startDate missing", "routines", without(routine, "startDate")));
		cases.add(bad("routine startDate year 0000", "routines", with(routine, "startDate", "0000-12-01")));
		cases.add(bad("routine isActive string", "routines", with(routine, "isActive", "true")));
		cases.add(bad("routine isActive null", "routines", with(routine, "isActive", null)));
		cases.add(bad("routine isActive missing", "routines", without(routine, "isActive")));
		cases.add(bad("routine sortOrder fraction", "routines", with(routine, "sortOrder", 2.5)));

		// routineSkip
		cases.add(bad("skip routineId null", "routineSkips", with(skip, "routineId", null)));
		cases.add(bad("skip routineId uppercase", "routineSkips", with(skip, "routineId", UPPER_ID)));
		cases.add(bad("skip routineId missing", "routineSkips", without(skip, "routineId")));
		cases.add(bad("skip date impossible", "routineSkips", with(skip, "date", "2026-04-31")));
		cases.add(bad("skip date null", "routineSkips", with(skip, "date", null)));
		cases.add(bad("skip date missing", "routineSkips", without(skip, "date")));
		cases.add(bad("skip date year 0000", "routineSkips", with(skip, "date", "0000-12-01")));
		return cases.stream();
	}

	/** 네 종류 모두에 공통인 필드(id, createdAt, updatedAt, deletedAt)의 틀린 값. */
	private static List<Arguments> commonCases(String arrayKey, Map<String, Object> valid) {
		String type = arrayKey + " ";
		List<Arguments> cases = new ArrayList<>();
		cases.add(bad(type + "id uppercase", arrayKey, with(valid, "id", UPPER_ID)));
		cases.add(bad(type + "id garbage", arrayKey, with(valid, "id", "not-a-uuid")));
		cases.add(bad(type + "id without hyphens", arrayKey, with(valid, "id", LOWER_ID.replace("-", ""))));
		cases.add(bad(type + "id null", arrayKey, with(valid, "id", null)));
		cases.add(bad(type + "id number", arrayKey, with(valid, "id", 1)));
		cases.add(bad(type + "id missing", arrayKey, without(valid, "id")));
		cases.add(bad(type + "createdAt without millis", arrayKey, with(valid, "createdAt", "2026-11-30T05:04:51Z")));
		cases.add(bad(type + "createdAt missing", arrayKey, without(valid, "createdAt")));
		cases.add(bad(type + "updatedAt two-digit millis", arrayKey, with(valid, "updatedAt", "2026-11-30T05:04:51.34Z")));
		cases.add(bad(type + "updatedAt four-digit fraction", arrayKey, with(valid, "updatedAt", "2026-11-30T05:04:51.3491Z")));
		cases.add(bad(type + "updatedAt offset instead of Z", arrayKey,
				with(valid, "updatedAt", "2026-11-30T14:04:51.349+09:00")));
		cases.add(bad(type + "updatedAt lowercase z", arrayKey, with(valid, "updatedAt", "2026-11-30T05:04:51.349z")));
		cases.add(bad(type + "updatedAt space separator", arrayKey, with(valid, "updatedAt", "2026-11-30 05:04:51.349Z")));
		cases.add(bad(type + "updatedAt impossible day", arrayKey, with(valid, "updatedAt", "2026-02-30T00:00:00.000Z")));
		cases.add(bad(type + "updatedAt hour 24", arrayKey, with(valid, "updatedAt", "2026-11-30T24:00:00.000Z")));
		cases.add(bad(type + "updatedAt second 60", arrayKey, with(valid, "updatedAt", "2026-11-30T23:59:60.000Z")));
		cases.add(bad(type + "updatedAt date only", arrayKey, with(valid, "updatedAt", "2026-11-30")));
		cases.add(bad(type + "updatedAt epoch number", arrayKey, with(valid, "updatedAt", 1790000000000L)));
		cases.add(bad(type + "updatedAt null", arrayKey, with(valid, "updatedAt", null)));
		cases.add(bad(type + "updatedAt missing", arrayKey, without(valid, "updatedAt")));
		cases.add(bad(type + "deletedAt bad format", arrayKey, with(valid, "deletedAt", "2026-11-30T05:04:51Z")));
		cases.add(bad(type + "deletedAt number", arrayKey, with(valid, "deletedAt", 0)));
		cases.add(bad(type + "deletedAt missing", arrayKey, without(valid, "deletedAt")));
		// 계약 1장: 연도는 0001~9999. 0000은 PostgreSQL이 기원전 1년으로 저장해서 돌려줄 때 값이 달라진다
		cases.add(bad(type + "createdAt year 0000", arrayKey, with(valid, "createdAt", "0000-11-30T05:04:51.349Z")));
		cases.add(bad(type + "updatedAt year 0000", arrayKey, with(valid, "updatedAt", "0000-11-30T05:04:51.349Z")));
		cases.add(bad(type + "deletedAt year 0000", arrayKey, with(valid, "deletedAt", "0000-11-30T05:04:51.349Z")));
		return cases;
	}

	private static Arguments bad(String label, String arrayKey, Map<String, Object> record) {
		return Arguments.of(label, arrayKey, record);
	}

	/** (설명, 요청 본문 전체). */
	static Stream<Arguments> invalidBodies() {
		Map<String, Object> full = changes().changes();
		Map<String, Object> noSkips = new LinkedHashMap<>(full);
		noSkips.remove("routineSkips");
		Map<String, Object> noCategories = new LinkedHashMap<>(full);
		noCategories.remove("categories");
		Map<String, Object> nullTodos = new LinkedHashMap<>(full);
		nullTodos.put("todos", null);
		Map<String, Object> todosObject = new LinkedHashMap<>(full);
		todosObject.put("todos", Map.of());
		Map<String, Object> elementNotObject = new LinkedHashMap<>(full);
		elementNotObject.put("todos", List.of("not an object"));
		Map<String, Object> nullElement = new LinkedHashMap<>(full);
		nullElement.put("categories", java.util.Arrays.asList((Object) null));
		return Stream.of(
				Arguments.of("body is an array", List.of()),
				Arguments.of("body is a string", "\"changes\""),
				Arguments.of("body is null", "null"),
				Arguments.of("empty object", Map.of()),
				Arguments.of("changes missing", Map.of("other", Map.of())),
				Arguments.of("changes null", java.util.Collections.singletonMap("changes", null)),
				Arguments.of("changes is an array", Map.of("changes", List.of())),
				Arguments.of("routineSkips key missing", Map.of("changes", noSkips)),
				Arguments.of("categories key missing", Map.of("changes", noCategories)),
				Arguments.of("todos is null", Map.of("changes", nullTodos)),
				Arguments.of("todos is an object", Map.of("changes", todosObject)),
				Arguments.of("array element is a string", Map.of("changes", elementNotObject)),
				Arguments.of("array element is null", Map.of("changes", nullElement)));
	}

}
