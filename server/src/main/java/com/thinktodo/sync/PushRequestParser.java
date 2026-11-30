package com.thinktodo.sync;

import java.time.Instant;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.List;
import java.util.UUID;
import java.util.function.Function;

import com.thinktodo.sync.dto.CategoryDto;
import com.thinktodo.sync.dto.ChangeSet;
import com.thinktodo.sync.dto.PushRequest;
import com.thinktodo.sync.dto.RoutineDto;
import com.thinktodo.sync.dto.RoutineSkipDto;
import com.thinktodo.sync.dto.TodoDto;

import tools.jackson.databind.JsonNode;

/**
 * push 본문을 계약 1~2장 기준으로 엄격하게 읽는다. 형식이 틀린 값이 하나라도 있으면
 * {@link InvalidRequestException}을 던지고, DB에는 아무것도 쓰기 전이라서 배치 전체가 거절된다.
 * <p>
 * Jackson의 자동 바인딩 대신 {@link JsonNode}를 직접 읽는다. 자동 바인딩은 문자열 "true"를 불리언으로,
 * 소수 1.5를 정수로, 빠진 키를 null로 슬며시 받아주기 때문이다.
 */
final class PushRequestParser {

	/** 계약 5장: 한 요청의 레코드 합계 상한. */
	static final int MAX_RECORDS = 500;

	private static final int NAME_MAX = 50;
	private static final int TITLE_MAX = 200;

	private PushRequestParser() {
	}

	static PushRequest parse(JsonNode body) {
		if (body == null || !body.isObject()) {
			throw new InvalidRequestException("request body must be a JSON object");
		}
		JsonNode changes = body.get("changes");
		if (changes == null || !changes.isObject()) {
			throw new InvalidRequestException("changes: must be an object");
		}
		JsonNode categories = array(changes, "categories");
		JsonNode todos = array(changes, "todos");
		JsonNode routines = array(changes, "routines");
		JsonNode routineSkips = array(changes, "routineSkips");

		int total = categories.size() + todos.size() + routines.size() + routineSkips.size();
		if (total > MAX_RECORDS) {
			throw new InvalidRequestException(
					"changes: at most " + MAX_RECORDS + " records per request (got " + total + ")");
		}
		return new PushRequest(new ChangeSet(
				records(categories, "categories", PushRequestParser::category),
				records(todos, "todos", PushRequestParser::todo),
				records(routines, "routines", PushRequestParser::routine),
				records(routineSkips, "routineSkips", PushRequestParser::routineSkip)));
	}

	private static JsonNode array(JsonNode changes, String key) {
		JsonNode node = changes.get(key);
		if (node == null || !node.isArray()) {
			throw new InvalidRequestException("changes." + key + ": must be an array");
		}
		return node;
	}

	private static <T> List<T> records(JsonNode array, String key, Function<Fields, T> reader) {
		List<T> records = new ArrayList<>(array.size());
		for (int i = 0; i < array.size(); i++) {
			String path = "changes." + key + "[" + i + "]";
			JsonNode element = array.get(i);
			if (!element.isObject()) {
				throw new InvalidRequestException(path + ": must be an object");
			}
			records.add(reader.apply(new Fields(element, path)));
		}
		return records;
	}

	private static CategoryDto category(Fields f) {
		return new CategoryDto(
				f.id("id"), f.timestamp("createdAt"), f.timestamp("updatedAt"), f.nullableTimestamp("deletedAt"),
				f.text("name", NAME_MAX), f.color("color"), f.integer("sortOrder"));
	}

	private static TodoDto todo(Fields f) {
		UUID id = f.id("id");
		Instant createdAt = f.timestamp("createdAt");
		Instant updatedAt = f.timestamp("updatedAt");
		Instant deletedAt = f.nullableTimestamp("deletedAt");
		LocalDate date = f.date("date");
		String title = f.text("title", TITLE_MAX);
		String memo = f.nullableMemo("memo");
		UUID categoryId = f.nullableId("categoryId");
		boolean isDone = f.bool("isDone");
		Instant doneAt = f.nullableTimestamp("doneAt");
		int sortOrder = f.integer("sortOrder");
		UUID routineId = f.nullableId("routineId");
		// 계약 2장: isDone이면 doneAt이 있고, 아니면 null이다
		if (isDone && doneAt == null) {
			throw f.invalid("doneAt", "is required when isDone is true");
		}
		if (!isDone && doneAt != null) {
			throw f.invalid("doneAt", "must be null when isDone is false");
		}
		return new TodoDto(id, createdAt, updatedAt, deletedAt, date, title, memo, categoryId, isDone, doneAt,
				sortOrder, routineId);
	}

	private static RoutineDto routine(Fields f) {
		return new RoutineDto(
				f.id("id"), f.timestamp("createdAt"), f.timestamp("updatedAt"), f.nullableTimestamp("deletedAt"),
				f.text("title", TITLE_MAX), f.nullableMemo("memo"), f.nullableId("categoryId"), f.weekdays("weekdays"),
				f.date("startDate"), f.integer("sortOrder"), f.bool("isActive"));
	}

	private static RoutineSkipDto routineSkip(Fields f) {
		return new RoutineSkipDto(
				f.id("id"), f.timestamp("createdAt"), f.timestamp("updatedAt"), f.nullableTimestamp("deletedAt"),
				f.id("routineId"), f.date("date"));
	}

	/** 레코드 한 개의 필드를 읽는 도구. 오류 메시지에 {@code changes.todos[1].title} 같은 경로를 붙인다. */
	private static final class Fields {

		private final JsonNode node;
		private final String path;

		Fields(JsonNode node, String path) {
			this.node = node;
			this.path = path;
		}

		InvalidRequestException invalid(String key, String problem) {
			return new InvalidRequestException(path + "." + key + ": " + problem);
		}

		/** 키가 없으면 거절한다. 값이 JSON null인 것과는 다르다(계약 1장: 키는 생략하지 않는다). */
		private JsonNode required(String key) {
			JsonNode value = node.get(key);
			if (value == null) {
				throw invalid(key, "is required");
			}
			return value;
		}

		UUID id(String key) {
			JsonNode value = required(key);
			return toId(key, value);
		}

		UUID nullableId(String key) {
			JsonNode value = required(key);
			return value.isNull() ? null : toId(key, value);
		}

		private UUID toId(String key, JsonNode value) {
			if (!value.isString()) {
				throw invalid(key, "must be a lowercase UUID string");
			}
			try {
				return SyncFormats.parseId(value.stringValue());
			}
			catch (IllegalArgumentException e) {
				throw invalid(key, "must be a lowercase UUID string");
			}
		}

		Instant timestamp(String key) {
			return toTimestamp(key, required(key));
		}

		Instant nullableTimestamp(String key) {
			JsonNode value = required(key);
			return value.isNull() ? null : toTimestamp(key, value);
		}

		private Instant toTimestamp(String key, JsonNode value) {
			if (!value.isString()) {
				throw invalid(key, "must be a UTC timestamp string like 2026-11-30T05:04:51.349Z");
			}
			try {
				return SyncFormats.parseTimestamp(value.stringValue());
			}
			catch (IllegalArgumentException e) {
				throw invalid(key, "must be a UTC timestamp string like 2026-11-30T05:04:51.349Z");
			}
		}

		LocalDate date(String key) {
			JsonNode value = required(key);
			if (!value.isString()) {
				throw invalid(key, "must be a calendar date string like 2026-12-01");
			}
			try {
				return SyncFormats.parseDate(value.stringValue());
			}
			catch (IllegalArgumentException e) {
				throw invalid(key, "must be a calendar date string like 2026-12-01");
			}
		}

		/** 길이는 UTF-16 단위로 센다. 앱(Swift)이 {@code String.utf16.count}로 같은 한도를 확인한다. */
		String text(String key, int maxLength) {
			JsonNode value = required(key);
			if (!value.isString()) {
				throw invalid(key, "must be a string");
			}
			String text = value.stringValue();
			if (text.isEmpty() || text.length() > maxLength) {
				throw invalid(key, "must be 1.." + maxLength + " characters");
			}
			rejectUnstorableChars(key, text);
			return text;
		}

		/** memo는 길이 제한이 없고 빈 문자열도 값이다. */
		String nullableMemo(String key) {
			JsonNode value = required(key);
			if (value.isNull()) {
				return null;
			}
			if (!value.isString()) {
				throw invalid(key, "must be a string or null");
			}
			String text = value.stringValue();
			rejectUnstorableChars(key, text);
			return text;
		}

		/**
		 * 계약 1장: NUL과 짝 없는 서로게이트는 거절한다. PostgreSQL text는 NUL을 저장하지 못하고(저장 단계에서 500),
		 * 짝 없는 서로게이트는 UTF-8로 인코딩될 때 '?'로 바뀌어 받은 값을 그대로 돌려주지 못한다.
		 */
		private void rejectUnstorableChars(String key, String text) {
			for (int i = 0; i < text.length(); i++) {
				char c = text.charAt(i);
				if (c == '\u0000') {
					throw invalid(key, "must not contain NUL characters");
				}
				if (Character.isHighSurrogate(c) && i + 1 < text.length() && Character.isLowSurrogate(text.charAt(i + 1))) {
					i++;
				}
				else if (Character.isSurrogate(c)) {
					throw invalid(key, "must not contain unpaired surrogates");
				}
			}
		}

		String color(String key) {
			JsonNode value = required(key);
			if (!value.isString() || !SyncFormats.isColor(value.stringValue())) {
				throw invalid(key, "must be an uppercase #RRGGBB string");
			}
			return value.stringValue();
		}

		boolean bool(String key) {
			JsonNode value = required(key);
			if (!value.isBoolean()) {
				throw invalid(key, "must be a boolean");
			}
			return value.booleanValue();
		}

		int integer(String key) {
			return toInt(key, required(key));
		}

		private int toInt(String key, JsonNode value) {
			if (!value.isIntegralNumber() || !value.canConvertToInt()) {
				throw invalid(key, "must be a 32-bit integer");
			}
			return value.intValue();
		}

		/** 1(월)..7(일), 오름차순, 중복 없음, 비어 있지 않음. */
		List<Integer> weekdays(String key) {
			JsonNode value = required(key);
			if (!value.isArray() || value.isEmpty()) {
				throw invalid(key, "must be a non-empty array of weekdays 1..7");
			}
			List<Integer> days = new ArrayList<>(value.size());
			int previous = 0;
			for (JsonNode element : value.values()) {
				if (!element.isIntegralNumber() || !element.canConvertToInt()) {
					throw invalid(key, "must contain only integers 1..7");
				}
				int day = element.intValue();
				if (day < 1 || day > 7) {
					throw invalid(key, "must contain only integers 1..7");
				}
				if (day <= previous) {
					throw invalid(key, "must be strictly ascending without duplicates");
				}
				days.add(day);
				previous = day;
			}
			return days;
		}

	}

}
