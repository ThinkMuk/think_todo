package com.thinktodo.sync;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.ArrayList;
import java.util.List;
import java.util.stream.Stream;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import tools.jackson.databind.JsonNode;

class SyncPullTest extends SyncTestBase {

	private static final String[] TYPES = { "categories", "todos", "routines", "routineSkips" };

	/** 서로 다른 push 다섯 번으로 네 종류를 섞어 넣는다. 변경 번호 순서는 todo1, category, routine, skip, todo2. */
	private void pushFiveRecordsOneByOne() {
		push(changes().todos(todo(id(1), T1)));
		push(changes().categories(category(id(2), T1)));
		push(changes().routines(routine(id(3), T1)));
		push(changes().routineSkips(routineSkip(id(4), T1)));
		push(changes().todos(todo(id(5), T1)));
	}

	/** DB 기준 변경 번호 오름차순 id 목록. */
	private List<String> idsInSeqOrder() {
		return jdbc.sql("""
				select id::text from (
				  select id, server_seq from categories union all select id, server_seq from todos
				  union all select id, server_seq from routines union all select id, server_seq from routine_skips) s
				order by server_seq
				""").query(String.class).list();
	}

	/** 한 페이지에 들어 있는 모든 종류의 id. 종류별로 묶여 있어서 종류 간 순서는 알 수 없다. */
	private static List<String> idsIn(JsonNode page) {
		List<String> ids = new ArrayList<>();
		for (String type : TYPES) {
			ids.addAll(field(page.get("changes").get(type), "id"));
		}
		return ids;
	}

	@Test
	void pullSinceZeroReturnsEverythingInSeqOrder() {
		pushFiveRecordsOneByOne();
		// 같은 종류 안의 순서를 보려고 todo를 하나 더 넣되, 변경 번호는 category보다 뒤로 가게 한다
		push(changes().todos(todo(id(0), T1), todo(id(6), T1)));

		JsonNode page = pull("?since=0");

		assertThat(keys(page)).containsExactly("changes", "nextSeq", "hasMore");
		assertThat(keys(page.get("changes"))).containsExactly("categories", "todos", "routines", "routineSkips");
		assertThat(field(page.get("changes").get("categories"), "id")).containsExactly(id(2));
		// 종류 안에서도 변경 번호 순이다. 같은 push 안에서는 보낸 순서(0, 6)대로 번호가 붙는다
		assertThat(field(page.get("changes").get("todos"), "id")).containsExactly(id(1), id(5), id(0), id(6));
		assertThat(field(page.get("changes").get("routines"), "id")).containsExactly(id(3));
		assertThat(field(page.get("changes").get("routineSkips"), "id")).containsExactly(id(4));
		assertThat(page.get("hasMore").booleanValue()).isFalse();
		assertThat(page.get("nextSeq").longValue()).isEqualTo(maxSeq());
	}

	@Test
	void pullWithoutParametersMeansSinceZero() {
		pushFiveRecordsOneByOne();

		JsonNode page = pull("");

		assertThat(idsIn(page)).containsExactlyInAnyOrderElementsOf(idsInSeqOrder());
		assertThat(page.get("nextSeq").longValue()).isEqualTo(maxSeq());
	}

	@Test
	void pullReturnsOnlyAfterSince() {
		pushFiveRecordsOneByOne();
		long since = serverSeqOf("categories", id(2));

		JsonNode page = pull("?since=" + since);

		// since 자체는 포함하지 않는다
		assertThat(idsIn(page)).containsExactlyInAnyOrder(id(3), id(4), id(5));
		assertThat(page.get("changes").get("categories").size()).isZero();
		assertThat(page.get("changes").get("todos").size()).isEqualTo(1);
		assertThat(page.get("nextSeq").longValue()).isEqualTo(serverSeqOf("todos", id(5)));
		assertThat(page.get("hasMore").booleanValue()).isFalse();
	}

	@Test
	void pullIncludesDeleted() {
		push(changes()
				.todos(with(todo(id(1), T1), "deletedAt", T1))
				.categories(with(category(id(2), T1), "deletedAt", T2)));

		JsonNode page = pull("");

		JsonNode deletedTodo = page.get("changes").get("todos").get(0);
		assertThat(deletedTodo.get("id").stringValue()).isEqualTo(id(1));
		assertThat(deletedTodo.get("deletedAt").stringValue()).isEqualTo(T1);
		assertThat(page.get("changes").get("categories").get(0).get("deletedAt").stringValue()).isEqualTo(T2);
	}

	@Test
	void pullShowsUpdatedRecordAgainAfterOldSince() {
		push(changes().todos(with(todo(id(1), T1), "title", "처음")));
		long since = maxSeq();
		push(changes().todos(with(todo(id(1), T2), "title", "바뀜")));

		JsonNode page = pull("?since=" + since);

		assertThat(field(page.get("changes").get("todos"), "title")).containsExactly("바뀜");
		assertThat(page.get("nextSeq").longValue()).isGreaterThan(since);
	}

	@Test
	void ignoredPushDoesNotAppearInPull() {
		push(changes().todos(todo(id(1), T2)));
		long since = maxSeq();
		push(changes().todos(todo(id(1), T1)));

		JsonNode page = pull("?since=" + since);

		assertThat(idsIn(page)).isEmpty();
		assertThat(page.get("nextSeq").longValue()).isEqualTo(since);
	}

	@Test
	void pullPaginates() {
		pushFiveRecordsOneByOne();
		List<String> expected = idsInSeqOrder();
		assertThat(expected).hasSize(5);

		JsonNode first = pull(0, 2);
		JsonNode second = pull(first.get("nextSeq").longValue(), 2);
		JsonNode third = pull(second.get("nextSeq").longValue(), 2);

		assertThat(idsIn(first)).containsExactlyInAnyOrderElementsOf(expected.subList(0, 2));
		assertThat(idsIn(second)).containsExactlyInAnyOrderElementsOf(expected.subList(2, 4));
		assertThat(idsIn(third)).containsExactlyInAnyOrderElementsOf(expected.subList(4, 5));
		assertThat(first.get("hasMore").booleanValue()).isTrue();
		assertThat(second.get("hasMore").booleanValue()).isTrue();
		assertThat(third.get("hasMore").booleanValue()).isFalse();
		// 이어 부르는 지점은 직전 페이지에서 가장 큰 변경 번호다
		assertThat(first.get("nextSeq").longValue()).isEqualTo(seqOfId(expected.get(1)));
		assertThat(second.get("nextSeq").longValue()).isEqualTo(seqOfId(expected.get(3)));
		assertThat(third.get("nextSeq").longValue()).isEqualTo(seqOfId(expected.get(4))).isEqualTo(maxSeq());
	}

	@Test
	void pullPaginationOneByOneVisitsEveryRecordOnceInSeqOrder() {
		pushFiveRecordsOneByOne();
		List<String> visited = new ArrayList<>();
		long since = 0;
		boolean hasMore = true;
		int calls = 0;
		while (hasMore) {
			JsonNode page = pull(since, 1);
			visited.addAll(idsIn(page));
			since = page.get("nextSeq").longValue();
			hasMore = page.get("hasMore").booleanValue();
			assertThat(++calls).isLessThanOrEqualTo(10);
		}

		assertThat(visited).containsExactlyElementsOf(idsInSeqOrder());
		assertThat(calls).isEqualTo(5);
	}

	@Test
	void pullHasMoreIsFalseWhenExactlyLimitRecordsRemain() {
		push(changes().todos(todo(id(1), T1)).categories(category(id(2), T1)));

		JsonNode page = pull(0, 2);

		assertThat(idsIn(page)).hasSize(2);
		assertThat(page.get("hasMore").booleanValue()).isFalse();
	}

	@Test
	void pullWithNothingNewKeepsSince() {
		pushFiveRecordsOneByOne();
		long since = maxSeq();

		JsonNode page = pull("?since=" + since);

		assertThat(idsIn(page)).isEmpty();
		assertThat(page.get("nextSeq").longValue()).isEqualTo(since);
		assertThat(page.get("hasMore").booleanValue()).isFalse();
		for (String type : TYPES) {
			assertThat(page.get("changes").get(type).isArray()).isTrue();
		}
	}

	@Test
	void pullOnEmptyDatabaseKeepsSinceAsGiven() {
		JsonNode fromZero = pull("");
		JsonNode fromFar = pull("?since=987654");

		assertThat(fromZero.get("nextSeq").longValue()).isZero();
		assertThat(fromFar.get("nextSeq").longValue()).isEqualTo(987654L);
		assertThat(idsIn(fromZero)).isEmpty();
	}

	@Test
	void pullBodiesCarryNoServerSeq() {
		push(changes()
				.categories(category(id(1), T1))
				.todos(todo(id(2), T1))
				.routines(routine(id(3), T1))
				.routineSkips(routineSkip(id(4), T1)));

		JsonNode changes = pull("").get("changes");

		assertThat(keys(changes.get("categories").get(0))).containsExactlyInAnyOrder(
				"id", "createdAt", "updatedAt", "deletedAt", "name", "color", "sortOrder");
		assertThat(keys(changes.get("todos").get(0))).containsExactlyInAnyOrder(
				"id", "createdAt", "updatedAt", "deletedAt", "date", "title", "memo", "categoryId", "isDone", "doneAt",
				"sortOrder", "routineId");
		assertThat(keys(changes.get("routines").get(0))).containsExactlyInAnyOrder(
				"id", "createdAt", "updatedAt", "deletedAt", "title", "memo", "categoryId", "weekdays", "startDate",
				"sortOrder", "isActive");
		assertThat(keys(changes.get("routineSkips").get(0))).containsExactlyInAnyOrder(
				"id", "createdAt", "updatedAt", "deletedAt", "routineId", "date");
	}

	@Test
	void pullDefaultLimitIs500AndLimitAboveMaxIsClampedTo1000() {
		Changes first = changes();
		Changes second = changes();
		for (int i = 0; i < 500; i++) {
			first.todos(todo(id(i), T1));
			second.todos(todo(id(1000 + i), T1));
		}
		push(first);
		push(second);
		push(changes().categories(category(id(5000), T1)));

		JsonNode byDefault = pull("");
		JsonNode clamped = pull("?limit=5000");
		JsonNode exactMax = pull("?limit=1000");

		assertThat(idsIn(byDefault)).hasSize(500);
		assertThat(byDefault.get("hasMore").booleanValue()).isTrue();
		assertThat(idsIn(clamped)).hasSize(1000);
		assertThat(clamped.get("hasMore").booleanValue()).isTrue();
		assertThat(idsIn(exactMax)).hasSize(1000);
		assertThat(exactMax.get("nextSeq").longValue()).isEqualTo(seqOfId(idsInSeqOrder().get(999)));
	}

	@ParameterizedTest
	@ValueSource(strings = { "?limit=0", "?limit=-1", "?limit=abc", "?limit=1.5", "?since=-1", "?since=abc",
			"?since=99999999999999999999", "?since=1&limit=0" })
	void invalidPullParametersReturn400(String query) {
		JsonNode body = pullRaw(query)
				.expectStatus().isBadRequest()
				.expectBody(JsonNode.class).returnResult().getResponseBody();

		assertThat(keys(body)).containsExactly("error");
		assertThat(error(body)).isNotBlank();
	}

	@Test
	void pullAcceptsNumbersBeyondIntRange() {
		long since = 5_000_000_000L;

		JsonNode page = pull("?since=" + since);

		assertThat(page.get("nextSeq").longValue()).isEqualTo(since);
	}

	private long seqOfId(String id) {
		return Stream.of("categories", "todos", "routines", "routine_skips")
				.flatMap(table -> jdbc.sql("select server_seq from " + table + " where id = cast(:id as uuid)")
						.param("id", id).query(Long.class).list().stream())
				.findFirst().orElseThrow();
	}

}
