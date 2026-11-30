package com.thinktodo.sync;

import static org.assertj.core.api.Assertions.assertThat;

import java.time.LocalDate;
import java.util.UUID;

import org.junit.jupiter.api.Test;

/** 계약 3장 검증값. 앱과 이전 스크립트도 같은 값을 내는 테스트를 가진다. */
class DeterministicIdsTest {

	private static final UUID ROUTINE_ID = UUID.fromString("3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b");
	private static final LocalDate DATE = LocalDate.parse("2026-12-01");

	@Test
	void routineTodoMatchesContractValue() {
		assertThat(DeterministicIds.routineTodo(ROUTINE_ID, DATE))
				.hasToString("bf84153c-1d2b-50b8-acf4-221ed950b28f");
	}

	@Test
	void routineSkipMatchesContractValue() {
		assertThat(DeterministicIds.routineSkip(ROUTINE_ID, DATE))
				.hasToString("5de3893f-5225-56d7-83f0-7241ad397270");
	}

	@Test
	void resultsAreVersion5AndDependOnRoutineAndDate() {
		UUID todo = DeterministicIds.routineTodo(ROUTINE_ID, DATE);

		assertThat(todo.version()).isEqualTo(5);
		assertThat(todo.variant()).isEqualTo(2);
		assertThat(todo).isNotEqualTo(DeterministicIds.routineTodo(ROUTINE_ID, DATE.plusDays(1)));
		assertThat(todo).isNotEqualTo(DeterministicIds.routineTodo(UUID.randomUUID(), DATE));
		assertThat(todo).isNotEqualTo(DeterministicIds.routineSkip(ROUTINE_ID, DATE));
	}

}
