package com.thinktodo.sync.dto;

import java.time.Instant;
import java.time.LocalDate;
import java.util.List;
import java.util.UUID;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.annotation.JsonProperty;

@JsonInclude(JsonInclude.Include.ALWAYS)
public record RoutineDto(
		UUID id,
		@Timestamp Instant createdAt,
		@Timestamp Instant updatedAt,
		@Timestamp Instant deletedAt,
		String title,
		String memo,
		UUID categoryId,
		List<Integer> weekdays,
		LocalDate startDate,
		int sortOrder,
		@JsonProperty("isActive") boolean isActive) implements SyncRecord {
}
