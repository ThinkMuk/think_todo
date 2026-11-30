package com.thinktodo.sync.dto;

import java.time.Instant;
import java.util.UUID;

import com.fasterxml.jackson.annotation.JsonInclude;

@JsonInclude(JsonInclude.Include.ALWAYS)
public record CategoryDto(
		UUID id,
		@Timestamp Instant createdAt,
		@Timestamp Instant updatedAt,
		@Timestamp Instant deletedAt,
		String name,
		String color,
		int sortOrder) implements SyncRecord {
}
