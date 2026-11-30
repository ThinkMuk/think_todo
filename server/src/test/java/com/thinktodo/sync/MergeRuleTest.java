package com.thinktodo.sync;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.Instant;

import org.junit.jupiter.api.Test;

import com.thinktodo.sync.MergeRule.Decision;

/** 계약 4장 표의 다섯 줄을 한 줄씩 확인한다. 순서(1→5)가 곧 우선순위이므로 앞 규칙이 뒤 규칙을 덮는 경우도 본다. */
class MergeRuleTest {

	private static final Instant EARLIER = Instant.parse("2026-11-30T05:00:00.000Z");
	private static final Instant LATER = Instant.parse("2026-11-30T05:00:00.001Z");

	@Test
	void noExistingRecordApplies() {
		// 1번: 기존이 없으면 기존 값 인자는 의미가 없다
		assertThat(MergeRule.decide(null, null, false, EARLIER, null)).isEqualTo(Decision.APPLY);
		assertThat(MergeRule.decide(LATER, LATER, false, EARLIER, null)).isEqualTo(Decision.APPLY);
	}

	@Test
	void deletedExistingIgnoresNewerIncoming() {
		// 2번: 삭제된 레코드는 더 늦은 수신으로도 바뀌지 않는다
		assertThat(MergeRule.decide(EARLIER, EARLIER, true, LATER, null)).isEqualTo(Decision.IGNORE);
	}

	@Test
	void deletedExistingIgnoresIncomingDeleteToo() {
		// 2번이 3번보다 앞선다: 이미 삭제된 레코드의 삭제 표시도 기존을 유지한다
		assertThat(MergeRule.decide(EARLIER, EARLIER, true, LATER, LATER)).isEqualTo(Decision.IGNORE);
	}

	@Test
	void incomingDeleteAppliesEvenIfOlder() {
		// 3번: updatedAt을 비교하지 않는다. 늦게 도착한 오래된 삭제도 이긴다
		assertThat(MergeRule.decide(LATER, null, true, EARLIER, EARLIER)).isEqualTo(Decision.APPLY);
	}

	@Test
	void newerIncomingApplies() {
		// 4번
		assertThat(MergeRule.decide(EARLIER, null, true, LATER, null)).isEqualTo(Decision.APPLY);
	}

	@Test
	void sameUpdatedAtIsIgnored() {
		// 5번: 같은 레코드를 다시 보내면 아무것도 바뀌지 않는다(멱등)
		assertThat(MergeRule.decide(EARLIER, null, true, EARLIER, null)).isEqualTo(Decision.IGNORE);
	}

	@Test
	void olderIncomingIsIgnored() {
		// 5번
		assertThat(MergeRule.decide(LATER, null, true, EARLIER, null)).isEqualTo(Decision.IGNORE);
	}

}
