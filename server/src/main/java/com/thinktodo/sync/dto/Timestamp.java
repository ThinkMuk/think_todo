package com.thinktodo.sync.dto;

import java.lang.annotation.ElementType;
import java.lang.annotation.Retention;
import java.lang.annotation.RetentionPolicy;
import java.lang.annotation.Target;

import com.fasterxml.jackson.annotation.JacksonAnnotationsInside;

import tools.jackson.databind.annotation.JsonSerialize;

/** 레코드 구성요소에 붙이면 {@link TimestampSerializer}로 쓴다. null이면 직렬화기를 거치지 않고 JSON null이 된다. */
@Retention(RetentionPolicy.RUNTIME)
@Target({ ElementType.RECORD_COMPONENT, ElementType.FIELD, ElementType.METHOD, ElementType.PARAMETER })
@JacksonAnnotationsInside
@JsonSerialize(using = TimestampSerializer.class)
@interface Timestamp {
}
