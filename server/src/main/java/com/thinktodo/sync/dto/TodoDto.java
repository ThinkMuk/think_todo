package com.thinktodo.sync.dto;

import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;

@JsonInclude(JsonInclude.Include.ALWAYS)
public record TodoDto(
		UUID id,
		@Timestamp Instant createdAt,
		@Timestamp Instant updatedAt,
		@Timestamp Instant deletedAt,
		LocalDate date,
		String title,
		String memo,
		UUID categoryId,
		@JsonProperty("isDone") boolean isDone,
		@Timestamp Instant doneAt,
		int sortOrder,
		UUID routineId) implements SyncRecord {
}
