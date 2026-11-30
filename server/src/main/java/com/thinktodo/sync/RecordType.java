package com.thinktodo.sync;

import com.fasterxml.jackson.annotation.JsonValue;
import com.thinktodo.sync.dto.CategoryDto;
import com.thinktodo.sync.dto.RoutineDto;
import com.thinktodo.sync.dto.RoutineSkipDto;
import com.thinktodo.sync.dto.SyncRecord;
import com.thinktodo.sync.dto.TodoDto;

/** 동기화 레코드 종류. 계약 5장의 {@code type} 값이 그대로 JSON 이름이다. */
public enum RecordType {

	CATEGORY("category"),
	TODO("todo"),
	ROUTINE("routine"),
	ROUTINE_SKIP("routineSkip");

	private final String wireName;

	RecordType(String wireName) {
		this.wireName = wireName;
	}

	@JsonValue
	public String wireName() {
		return wireName;
	}

	public static RecordType of(SyncRecord record) {
		return switch (record) {
			case CategoryDto c -> CATEGORY;
			case TodoDto t -> TODO;
			case RoutineDto r -> ROUTINE;
			case RoutineSkipDto s -> ROUTINE_SKIP;
		};
	}

}
