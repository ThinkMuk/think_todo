package com.thinktodo.sync;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import org.junit.jupiter.api.Test;

import tools.jackson.databind.JsonNode;

/** 계약 1장 값 형식: 서버는 받은 값을 그대로 돌려준다. 시각 문자열, null 키, weekdays 왕복을 본다. */
class JsonFormatTest extends SyncTestBase {

	private static final String MILLIS = "2026-11-30T05:04:51.349Z";

	@Test
	void timestampKeepsSameStringThroughPushAndPull() {
		Map<String, Object> record = todo(id(1), MILLIS);
		record.put("createdAt", "2026-11-30T05:04:50.001Z");
		record.put("isDone", true);
		record.put("doneAt", "2026-11-30T05:04:50.999Z");
		record.put("deletedAt", "2026-11-30T05:04:51.349Z");

		push(changes().todos(record));
		JsonNode todo = pull("").get("changes").get("todos").get(0);

		assertThat(todo.get("createdAt").stringValue()).isEqualTo("2026-11-30T05:04:50.001Z");
		assertThat(todo.get("updatedAt").stringValue()).isEqualTo(MILLIS);
		assertThat(todo.get("doneAt").stringValue()).isEqualTo("2026-11-30T05:04:50.999Z");
		assertThat(todo.get("deletedAt").stringValue()).isEqualTo("2026-11-30T05:04:51.349Z");
	}

	@Test
	void zeroMillisStillHasThreeDigits() {
		Map<String, Object> record = todo(id(1), "2026-11-30T05:04:51.000Z");
		record.put("createdAt", "2026-11-30T05:04:00.000Z");
		record.put("isDone", true);
		record.put("doneAt", "2026-11-30T05:04:51.000Z");
		record.put("deletedAt", "2026-11-30T05:05:00.000Z");

		push(changes().todos(record));
		JsonNode todo = pull("").get("changes").get("todos").get(0);

		assertThat(todo.get("createdAt").stringValue()).isEqualTo("2026-11-30T05:04:00.000Z");
		assertThat(todo.get("updatedAt").stringValue()).isEqualTo("2026-11-30T05:04:51.000Z");
		assertThat(todo.get("doneAt").stringValue()).isEqualTo("2026-11-30T05:04:51.000Z");
		assertThat(todo.get("deletedAt").stringValue()).isEqualTo("2026-11-30T05:05:00.000Z");
	}

	@Test
	void trailingZeroMillisAreNotTrimmed() {
		push(changes().categories(
				with(category(id(1), "2026-11-30T05:04:51.100Z"), "createdAt", "2026-11-30T05:04:51.010Z"),
				category(id(2), "2026-11-30T05:04:51.120Z")));

		JsonNode categories = pull("").get("changes").get("categories");

		assertThat(field(categories, "updatedAt")).containsExactly("2026-11-30T05:04:51.100Z",
				"2026-11-30T05:04:51.120Z");
		assertThat(categories.get(0).get("createdAt").stringValue()).isEqualTo("2026-11-30T05:04:51.010Z");
	}

	@Test
	void timestampsInRejectedUseTheSameFormat() {
		push(changes().todos(with(todo(id(1), "2026-11-30T05:04:51.000Z"), "createdAt", "2026-11-30T01:00:00.500Z")));

		JsonNode rejected = push(changes().todos(todo(id(1), "2026-11-30T05:04:50.999Z"))).get("rejected").get(0);

		assertThat(rejected.get("updatedAt").stringValue()).isEqualTo("2026-11-30T05:04:51.000Z");
		assertThat(rejected.get("createdAt").stringValue()).isEqualTo("2026-11-30T01:00:00.500Z");
	}

	@Test
	void nullValuesAreWrittenAsNullKeysNotOmitted() {
		push(changes()
				.todos(todo(id(1), T1))
				.routines(routine(id(2), T1))
				.categories(category(id(3), T1)));

		JsonNode changes = pull("").get("changes");
		JsonNode todo = changes.get("todos").get(0);
		JsonNode routine = changes.get("routines").get(0);

		for (String key : List.of("memo", "categoryId", "doneAt", "routineId", "deletedAt")) {
			assertThat(todo.has(key)).as("todo.%s 키", key).isTrue();
			assertThat(todo.get(key).isNull()).as("todo.%s 값", key).isTrue();
		}
		for (String key : List.of("memo", "categoryId", "deletedAt")) {
			assertThat(routine.has(key)).as("routine.%s 키", key).isTrue();
			assertThat(routine.get(key).isNull()).as("routine.%s 값", key).isTrue();
		}
		assertThat(changes.get("categories").get(0).get("deletedAt").isNull()).isTrue();
	}

	@Test
	void rejectedKeepsNullKeys() {
		push(changes().routineSkips(routineSkip(id(1), T2)));

		JsonNode rejected = push(changes().routineSkips(routineSkip(id(1), T1))).get("rejected").get(0);

		assertThat(rejected.has("deletedAt")).isTrue();
		assertThat(rejected.get("deletedAt").isNull()).isTrue();
		assertThat(rejected.get("type").stringValue()).isEqualTo("routineSkip");
	}

	@Test
	void emptyStringMemoStaysEmptyStringNotNull() {
		push(changes().todos(with(todo(id(1), T1), "memo", "")));

		JsonNode todo = pull("").get("changes").get("todos").get(0);

		assertThat(todo.get("memo").isString()).isTrue();
		assertThat(todo.get("memo").stringValue()).isEmpty();
	}

	@Test
	void nonNullReferencesAndMemoComeBackAsGiven() {
		push(changes()
				.todos(with(with(with(todo(id(1), T1), "memo", "줄1\n줄2 \"인용\" \\ 😀"), "categoryId", id(10)),
						"routineId", id(11)))
				.routines(with(with(routine(id(2), T1), "memo", "루틴 메모"), "categoryId", id(12))));

		JsonNode changes = pull("").get("changes");

		JsonNode todo = changes.get("todos").get(0);
		assertThat(todo.get("memo").stringValue()).isEqualTo("줄1\n줄2 \"인용\" \\ 😀");
		assertThat(todo.get("categoryId").stringValue()).isEqualTo(id(10));
		assertThat(todo.get("routineId").stringValue()).isEqualTo(id(11));
		JsonNode routine = changes.get("routines").get(0);
		assertThat(routine.get("memo").stringValue()).isEqualTo("루틴 메모");
		assertThat(routine.get("categoryId").stringValue()).isEqualTo(id(12));
	}

	@Test
	void weekdaysRoundTrip() {
		push(changes().routines(
				with(routine(id(1), T1), "weekdays", List.of(1, 7)),
				with(routine(id(2), T1), "weekdays", List.of(1, 2, 3, 4, 5, 6, 7)),
				with(routine(id(3), T1), "weekdays", List.of(4))));

		JsonNode routines = pull("").get("changes").get("routines");

		assertThat(weekdays(routines.get(0))).containsExactly(1, 7);
		assertThat(weekdays(routines.get(1))).containsExactly(1, 2, 3, 4, 5, 6, 7);
		assertThat(weekdays(routines.get(2))).containsExactly(4);
		// 문자열이 아니라 숫자로 나간다
		assertThat(routines.get(0).get("weekdays").get(0).isIntegralNumber()).isTrue();
	}

	@Test
	void weekdaysRoundTripThroughRejected() {
		push(changes().routines(with(routine(id(1), T2), "weekdays", List.of(1, 7))));

		JsonNode rejected = push(changes().routines(routine(id(1), T1))).get("rejected").get(0);

		assertThat(weekdays(rejected)).containsExactly(1, 7);
	}

	@Test
	void calendarDatesAreNotShifted() {
		push(changes()
				.todos(with(todo(id(1), T1), "date", "2026-01-01"), with(todo(id(2), T1), "date", "2028-02-29"))
				.routines(with(routine(id(3), T1), "startDate", "2026-12-31"))
				.routineSkips(with(routineSkip(id(4), T1), "date", "2026-03-08")));

		JsonNode changes = pull("").get("changes");

		assertThat(field(changes.get("todos"), "date")).containsExactly("2026-01-01", "2028-02-29");
		assertThat(changes.get("routines").get(0).get("startDate").stringValue()).isEqualTo("2026-12-31");
		assertThat(changes.get("routineSkips").get(0).get("date").stringValue()).isEqualTo("2026-03-08");
	}

	@Test
	void yearBoundariesOfTheContractRoundTripUnchanged() {
		// 계약 1장: 시각과 달력 날짜의 연도는 0001~9999. 양 끝 값이 거절되지도, 저장 중에 바뀌지도 않아야 한다
		String earliest = "0001-01-01T00:00:00.000Z";
		String latest = "9999-12-31T23:59:59.999Z";
		push(changes()
				.todos(with(with(todo(id(1), earliest), "createdAt", earliest), "date", "0001-01-01"),
						with(with(todo(id(2), latest), "deletedAt", latest), "date", "9999-12-31"))
				.routines(with(routine(id(3), latest), "startDate", "9999-12-31"))
				.routineSkips(with(routineSkip(id(4), earliest), "date", "0001-01-01")));

		JsonNode changes = pull("").get("changes");

		JsonNode first = changes.get("todos").get(0);
		assertThat(first.get("createdAt").stringValue()).isEqualTo(earliest);
		assertThat(first.get("updatedAt").stringValue()).isEqualTo(earliest);
		assertThat(first.get("date").stringValue()).isEqualTo("0001-01-01");
		JsonNode second = changes.get("todos").get(1);
		assertThat(second.get("updatedAt").stringValue()).isEqualTo(latest);
		assertThat(second.get("deletedAt").stringValue()).isEqualTo(latest);
		assertThat(second.get("date").stringValue()).isEqualTo("9999-12-31");
		assertThat(changes.get("routines").get(0).get("startDate").stringValue()).isEqualTo("9999-12-31");
		JsonNode skip = changes.get("routineSkips").get(0);
		assertThat(skip.get("updatedAt").stringValue()).isEqualTo(earliest);
		assertThat(skip.get("date").stringValue()).isEqualTo("0001-01-01");
	}

	@Test
	void booleansAndIntegersKeepTheirJsonTypes() {
		push(changes()
				.todos(with(with(with(todo(id(1), T1), "isDone", true), "doneAt", T1), "sortOrder", -3))
				.routines(with(routine(id(2), T1), "isActive", false)));

		JsonNode changes = pull("").get("changes");

		JsonNode todo = changes.get("todos").get(0);
		assertThat(todo.get("isDone").isBoolean()).isTrue();
		assertThat(todo.get("isDone").booleanValue()).isTrue();
		assertThat(todo.get("sortOrder").isIntegralNumber()).isTrue();
		assertThat(todo.get("sortOrder").intValue()).isEqualTo(-3);
		JsonNode routine = changes.get("routines").get(0);
		assertThat(routine.get("isActive").isBoolean()).isTrue();
		assertThat(routine.get("isActive").booleanValue()).isFalse();
	}

	@Test
	void categoryFieldsComeBackAsGiven() {
		push(changes().categories(
				with(with(with(category(id(1), T1), "name", "운동 💪"), "color", "#0A1B2C"), "sortOrder", 12)));

		JsonNode category = pull("").get("changes").get("categories").get(0);

		assertThat(category.get("name").stringValue()).isEqualTo("운동 💪");
		assertThat(category.get("color").stringValue()).isEqualTo("#0A1B2C");
		assertThat(category.get("sortOrder").intValue()).isEqualTo(12);
	}

	@Test
	void pushResponseTypesAndStatusesAreContractWords() {
		JsonNode response = push(changes()
				.categories(category(id(1), T1))
				.todos(todo(id(2), T1))
				.routines(routine(id(3), T1))
				.routineSkips(routineSkip(id(4), T1)));

		JsonNode first = response.get("results").get(0);
		assertThat(keys(first)).containsExactly("type", "id", "status");
		assertThat(response.get("serverSeq").isIntegralNumber()).isTrue();
	}

	private static List<Integer> weekdays(JsonNode record) {
		List<Integer> values = new ArrayList<>();
		for (JsonNode day : record.get("weekdays").values()) {
			values.add(day.intValue());
		}
		return values;
	}

}
