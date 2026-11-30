package com.thinktodo.sync.dto;

import java.util.List;
import java.util.UUID;

import com.thinktodo.sync.RecordType;

import tools.jackson.databind.JsonNode;

/**
 * 계약 5장 push 응답.
 *
 * @param results 보낸 레코드마다 하나, 보낸 순서대로(종류는 categories → todos → routines → routineSkips)
 * @param rejected IGNORED된 레코드의 서버 쪽 현재 상태. 레코드 필드에 {@code type}이 덧붙는다
 * @param serverSeq 이 요청을 처리한 뒤 서버의 최신 변경 번호
 */
public record PushResponse(List<Result> results, List<JsonNode> rejected, long serverSeq) {

	public enum Status {
		APPLIED,
		IGNORED
	}

	public record Result(RecordType type, UUID id, Status status) {
	}

}
