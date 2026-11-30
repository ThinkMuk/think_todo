package com.thinktodo.sync;

/** 요청 형식이 계약 1~2장을 어겼을 때. 컨트롤러가 400 {@code {"error": message}}로 바꾼다. */
public class InvalidRequestException extends RuntimeException {

	public InvalidRequestException(String message) {
		super(message);
	}

}
