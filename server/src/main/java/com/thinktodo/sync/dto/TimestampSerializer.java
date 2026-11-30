package com.thinktodo.sync.dto;

import java.time.Instant;

import com.thinktodo.sync.SyncFormats;

import tools.jackson.core.JsonGenerator;
import tools.jackson.databind.SerializationContext;
import tools.jackson.databind.ValueSerializer;

/** 시각을 계약 1장 형식(UTC, 밀리초 3자리, Z)으로 쓴다. 기본 {@code Instant} 직렬화는 밀리초 0을 생략한다. */
public final class TimestampSerializer extends ValueSerializer<Instant> {

	@Override
	public void serialize(Instant value, JsonGenerator generator, SerializationContext context) {
		generator.writeString(SyncFormats.formatTimestamp(value));
	}

}
