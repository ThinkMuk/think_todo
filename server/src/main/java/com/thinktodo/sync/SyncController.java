package com.thinktodo.sync;

import org.springframework.beans.TypeMismatchException;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import com.thinktodo.sync.dto.PullResponse;
import com.thinktodo.sync.dto.PushResponse;

import tools.jackson.databind.JsonNode;

/**
 * 계약 5장 {@code POST /sync/push}, {@code GET /sync/pull}. 요청 오류는 400 {@code {"error": string}}이다.
 * 오류 처리는 이 컨트롤러 안에 둔다. 전역 처리기를 두면 인증·404 응답까지 건드릴 수 있다.
 */
@RestController
@RequestMapping("/api/v1/sync")
public class SyncController {

	static final int DEFAULT_LIMIT = 500;
	static final int MAX_LIMIT = 1000;

	public record ErrorBody(String error) {
	}

	private final SyncService syncService;

	public SyncController(SyncService syncService) {
		this.syncService = syncService;
	}

	/** 본문은 {@link JsonNode}로 받아서 {@link PushRequestParser}가 계약대로 엄격하게 읽는다. */
	@PostMapping("/push")
	public PushResponse push(@RequestBody JsonNode body) {
		return syncService.push(PushRequestParser.parse(body).changes());
	}

	/** {@code limit}이 최대(1000)를 넘으면 최대로 줄여서 처리한다. 1 미만이거나 숫자가 아니면 400. */
	@GetMapping("/pull")
	public PullResponse pull(@RequestParam(defaultValue = "0") long since,
			@RequestParam(defaultValue = "" + DEFAULT_LIMIT) long limit) {
		if (since < 0) {
			throw new InvalidRequestException("since: must be 0 or greater");
		}
		if (limit < 1) {
			throw new InvalidRequestException("limit: must be 1 or greater");
		}
		return syncService.pull(since, (int) Math.min(limit, MAX_LIMIT));
	}

	@ExceptionHandler(InvalidRequestException.class)
	ResponseEntity<ErrorBody> invalidRequest(InvalidRequestException e) {
		return badRequest(e.getMessage());
	}

	@ExceptionHandler(HttpMessageNotReadableException.class)
	ResponseEntity<ErrorBody> unreadableBody(HttpMessageNotReadableException e) {
		return badRequest("request body must be valid JSON");
	}

	@ExceptionHandler(TypeMismatchException.class)
	ResponseEntity<ErrorBody> typeMismatch(TypeMismatchException e) {
		return badRequest(e.getPropertyName() + ": invalid value");
	}

	private static ResponseEntity<ErrorBody> badRequest(String message) {
		return ResponseEntity.status(HttpStatus.BAD_REQUEST).body(new ErrorBody(message));
	}

}
