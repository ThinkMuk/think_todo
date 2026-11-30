package com.thinktodo.sync;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.Mockito.doAnswer;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicBoolean;

import org.junit.jupiter.api.Test;
import org.springframework.test.context.bean.override.mockito.MockitoSpyBean;

import tools.jackson.databind.JsonNode;

/**
 * pull이 네 테이블을 같은 스냅샷에서 읽는다는 것을 고정한다. {@code SyncService.pull}의
 * {@code isolation = REPEATABLE_READ}를 지우면 이 테스트가 실패한다.
 * <p>
 * 리포지토리를 spy로 감싸서 pull의 첫 조회(categories)와 둘째 조회(todos) 사이에 push를 커밋시킨다.
 * spy가 컨텍스트 캐시 키를 바꾸므로 다른 pull 테스트와 클래스를 나눴다.
 */
class SyncPullSnapshotTest extends SyncTestBase {

	private static final String[] TYPES = { "categories", "todos", "routines", "routineSkips" };

	@MockitoSpyBean
	private SyncRepository repository;

	@Test
	void pushCommittedBetweenTheFourReadsDoesNotMakeAPullSkipRecords() {
		AtomicBoolean pushed = new AtomicBoolean();
		doAnswer(invocation -> {
			// PostgreSQL의 REPEATABLE READ 스냅샷은 트랜잭션의 첫 조회에서 잡힌다. 그래서 실제 조회를 먼저 하고 끼운다
			Object categories = invocation.callRealMethod();
			if (pushed.compareAndSet(false, true)) {
				// 같은 push 안에서 category(번호가 앞), todo(번호가 뒤) 순으로 커밋된다. pull은 todo 조회부터 이 push를 본다
				push(changes().categories(category(id(1), T1)).todos(todo(id(2), T1)));
			}
			return categories;
		}).when(repository).categoriesAfter(anyLong(), anyInt());

		JsonNode racing = pull("?since=0");

		assertThat(pushed).as("pull의 조회 사이에 push가 끼어들었다").isTrue();
		assertThat(totalRecords()).isEqualTo(2);
		// READ COMMITTED였다면 racing은 todo만 담고 nextSeq가 todo의 번호가 되어, category는 영영 받지 못한다.
		// 클라이언트처럼 nextSeq로 이어서 받았을 때 두 레코드가 모두 와야 한다
		JsonNode following = pull("?since=" + racing.get("nextSeq").longValue());
		List<String> received = new ArrayList<>(idsIn(racing));
		received.addAll(idsIn(following));
		assertThat(received).containsExactlyInAnyOrder(id(1), id(2));
	}

	private static List<String> idsIn(JsonNode page) {
		List<String> ids = new ArrayList<>();
		for (String type : TYPES) {
			ids.addAll(field(page.get("changes").get(type), "id"));
		}
		return ids;
	}

}
