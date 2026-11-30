package com.thinktodo.sync.dto;

import java.time.Instant;
import java.time.LocalDate;
import java.util.UUID;

import com.fasterxml.jackson.annotation.JsonInclude;

@JsonInclude(JsonInclude.Include.ALWAYS)
public record RoutineSkipDto(
		UUID id,
		@Timestamp Instant createdAt,
		@Timestamp Instant updatedAt,
		@Timestamp Instant deletedAt,
		UUID routineId,
		LocalDate date) implements SyncRecord {
}
