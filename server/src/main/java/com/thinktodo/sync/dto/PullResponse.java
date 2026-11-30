package com.thinktodo.sync.dto;

/** 계약 5장 pull 응답. */
public record PullResponse(ChangeSet changes, long nextSeq, boolean hasMore) {
}
