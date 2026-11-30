package com.thinktodo.sync.dto;

import java.time.Instant;
import java.util.UUID;

/** 계약 2장 공통 필드. 서버가 붙이는 변경 번호는 레코드 본문에 없다. */
public sealed interface SyncRecord permits CategoryDto, TodoDto, RoutineDto, RoutineSkipDto {

	UUID id();

	Instant createdAt();

	Instant updatedAt();

	/** 삭제되지 않았으면 null. */
	Instant deletedAt();

}
