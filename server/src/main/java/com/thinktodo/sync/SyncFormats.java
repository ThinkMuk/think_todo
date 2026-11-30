package com.thinktodo.sync;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.UUID;
import java.util.regex.Pattern;

/**
 * 계약 1장 값 형식. 파싱은 정규식으로 모양을 먼저 확인하고, 값으로 만든 뒤 다시 포맷해 원문과 같은지까지 본다.
 * 그래서 없는 날짜(2월 30일), 24시, 윤초(60초)처럼 자바가 슬며시 받아주는 값도 거절된다.
 */
public final class SyncFormats {

	private static final Pattern ID = Pattern.compile("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}");
	private static final Pattern TIMESTAMP_SHAPE = Pattern.compile("\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}\\.\\d{3}Z");
	private static final Pattern DATE_SHAPE = Pattern.compile("\\d{4}-\\d{2}-\\d{2}");
	private static final Pattern COLOR = Pattern.compile("#[0-9A-F]{6}");

	/** 밀리초가 0이어도 3자리를 생략하지 않는다. */
	private static final DateTimeFormatter TIMESTAMP = DateTimeFormatter
			.ofPattern("uuuu-MM-dd'T'HH:mm:ss.SSS'Z'")
			.withZone(ZoneOffset.UTC);

	private SyncFormats() {
	}

	public static String formatTimestamp(Instant instant) {
		return TIMESTAMP.format(instant);
	}

	/** @throws IllegalArgumentException 계약 형식이 아닐 때 */
	public static Instant parseTimestamp(String text) {
		if (!TIMESTAMP_SHAPE.matcher(text).matches()) {
			throw new IllegalArgumentException("timestamp shape");
		}
		Instant instant;
		try {
			instant = Instant.parse(text);
		}
		catch (DateTimeParseException e) {
			throw new IllegalArgumentException("timestamp value", e);
		}
		if (!formatTimestamp(instant).equals(text) || isYearZero(text)) {
			throw new IllegalArgumentException("timestamp value");
		}
		return instant;
	}

	/** @throws IllegalArgumentException 계약 형식이 아닐 때 */
	public static LocalDate parseDate(String text) {
		if (!DATE_SHAPE.matcher(text).matches()) {
			throw new IllegalArgumentException("date shape");
		}
		LocalDate date;
		try {
			date = LocalDate.parse(text);
		}
		catch (DateTimeParseException e) {
			throw new IllegalArgumentException("date value", e);
		}
		if (!date.toString().equals(text) || isYearZero(text)) {
			throw new IllegalArgumentException("date value");
		}
		return date;
	}

	/**
	 * 계약 1장: 연도는 0001~9999. 모양 검사가 네 자리라서 9999는 이미 넘지 못하고, 0000만 따로 거른다.
	 * PostgreSQL은 0000년을 기원전 1년으로 저장해서 돌려줄 때 문자열이 달라진다.
	 */
	private static boolean isYearZero(String text) {
		return text.startsWith("0000");
	}

	/** 소문자 UUID만 받는다. */
	public static UUID parseId(String text) {
		if (!ID.matcher(text).matches()) {
			throw new IllegalArgumentException("id shape");
		}
		return UUID.fromString(text);
	}

	public static boolean isColor(String text) {
		return COLOR.matcher(text).matches();
	}

}
