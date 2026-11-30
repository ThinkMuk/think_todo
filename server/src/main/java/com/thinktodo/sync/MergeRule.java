package com.thinktodo.sync;

import java.time.Instant;

/** 계약 4장 병합 규칙. 표의 순서가 곧 우선순위라서 위에서부터 첫 번째로 맞는 줄이 결과다. */
public final class MergeRule {

	public enum Decision {
		/** 수신을 저장한다(APPLIED). */
		APPLY,
		/** 기존을 유지한다(IGNORED). */
		IGNORE
	}

	private MergeRule() {
	}

	/** {@code existingPresent}가 false이면 기존 값 인자는 보지 않는다. */
	public static Decision decide(Instant existingUpdatedAt, Instant existingDeletedAt, boolean existingPresent,
			Instant incomingUpdatedAt, Instant incomingDeletedAt) {
		if (!existingPresent) {
			return Decision.APPLY; // 1
		}
		if (existingDeletedAt != null) {
			return Decision.IGNORE; // 2: 삭제는 항상 이긴다
		}
		if (incomingDeletedAt != null) {
			return Decision.APPLY; // 3: updatedAt을 비교하지 않는다
		}
		return incomingUpdatedAt.isAfter(existingUpdatedAt) ? Decision.APPLY : Decision.IGNORE; // 4, 5
	}

}
