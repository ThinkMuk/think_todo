package com.thinktodo.sync;

import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Optional;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

import com.thinktodo.sync.MergeRule.Decision;
import com.thinktodo.sync.SyncRepository.Sequenced;
import com.thinktodo.sync.dto.CategoryDto;
import com.thinktodo.sync.dto.ChangeSet;
import com.thinktodo.sync.dto.PullResponse;
import com.thinktodo.sync.dto.PushResponse;
import com.thinktodo.sync.dto.PushResponse.Result;
import com.thinktodo.sync.dto.PushResponse.Status;
import com.thinktodo.sync.dto.RoutineDto;
import com.thinktodo.sync.dto.RoutineSkipDto;
import com.thinktodo.sync.dto.SyncRecord;
import com.thinktodo.sync.dto.TodoDto;

import tools.jackson.databind.JsonNode;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.node.ObjectNode;

/** 계약 5장 push·pull. 형식 검증은 호출 전에 끝나 있어야 한다(검증 실패가 DB를 건드리지 못하게). */
@Service
public class SyncService {

	private final SyncRepository repository;
	private final ObjectMapper objectMapper;

	public SyncService(SyncRepository repository, ObjectMapper objectMapper) {
		this.repository = repository;
		this.objectMapper = objectMapper;
	}

	/**
	 * 한 트랜잭션에서 레코드를 하나씩 병합한다. 시작할 때 권고 잠금을 잡아서 push끼리 직렬화한다.
	 * 처리 순서는 categories → todos → routines → routineSkips이고, 각 배열 안에서는 보낸 순서다.
	 */
	// READ COMMITTED여야 잠금을 기다린 뒤의 find가 앞 push가 커밋한 결과를 본다(REPEATABLE READ면 스냅샷이 대기 전에 잡혀 직렬화 오류가 난다)
	@Transactional(isolation = Isolation.READ_COMMITTED)
	public PushResponse push(ChangeSet changes) {
		repository.lockPush();
		List<Result> results = new ArrayList<>();
		List<JsonNode> rejected = new ArrayList<>();
		changes.categories().forEach(record -> merge(record, results, rejected));
		changes.todos().forEach(record -> merge(record, results, rejected));
		changes.routines().forEach(record -> merge(record, results, rejected));
		changes.routineSkips().forEach(record -> merge(record, results, rejected));
		return new PushResponse(results, rejected, repository.latestSeq());
	}

	private void merge(SyncRecord incoming, List<Result> results, List<JsonNode> rejected) {
		RecordType type = RecordType.of(incoming);
		Optional<SyncRecord> existing = repository.find(type, incoming.id());
		Decision decision = MergeRule.decide(
				existing.map(SyncRecord::updatedAt).orElse(null),
				existing.map(SyncRecord::deletedAt).orElse(null),
				existing.isPresent(),
				incoming.updatedAt(),
				incoming.deletedAt());
		if (decision == Decision.APPLY) {
			repository.save(incoming);
			results.add(new Result(type, incoming.id(), Status.APPLIED));
		}
		else {
			results.add(new Result(type, incoming.id(), Status.IGNORED));
			rejected.add(withType(existing.orElseThrow(), type));
		}
	}

	/** 서버가 유지한 레코드에 {@code type}을 덧붙인 JSON. */
	private JsonNode withType(SyncRecord record, RecordType type) {
		ObjectNode node = objectMapper.valueToTree(record);
		node.put("type", type.wireName());
		return node;
	}

	/**
	 * 네 테이블에서 각각 {@code limit + 1}개씩 읽어 변경 번호 순으로 합친 뒤 앞에서 {@code limit}개를 돌려준다.
	 * 하나가 남으면 {@code hasMore}가 정확히 true가 된다. 네 번의 읽기가 같은 스냅샷을 보도록
	 * REPEATABLE READ로 연다(읽기 사이에 커밋된 push가 한 테이블에만 보이면 안 된다).
	 */
	@Transactional(readOnly = true, isolation = Isolation.REPEATABLE_READ)
	public PullResponse pull(long since, int limit) {
		int fetch = limit + 1;
		List<Sequenced<? extends SyncRecord>> merged = new ArrayList<>();
		merged.addAll(repository.categoriesAfter(since, fetch));
		merged.addAll(repository.todosAfter(since, fetch));
		merged.addAll(repository.routinesAfter(since, fetch));
		merged.addAll(repository.routineSkipsAfter(since, fetch));
		merged.sort(Comparator.comparingLong(Sequenced::serverSeq));

		boolean hasMore = merged.size() > limit;
		List<Sequenced<? extends SyncRecord>> page = hasMore ? merged.subList(0, limit) : merged;

		List<CategoryDto> categories = new ArrayList<>();
		List<TodoDto> todos = new ArrayList<>();
		List<RoutineDto> routines = new ArrayList<>();
		List<RoutineSkipDto> routineSkips = new ArrayList<>();
		for (Sequenced<? extends SyncRecord> item : page) {
			switch (item.record()) {
				case CategoryDto c -> categories.add(c);
				case TodoDto t -> todos.add(t);
				case RoutineDto r -> routines.add(r);
				case RoutineSkipDto s -> routineSkips.add(s);
			}
		}
		long nextSeq = page.isEmpty() ? since : page.get(page.size() - 1).serverSeq();
		return new PullResponse(new ChangeSet(categories, todos, routines, routineSkips), nextSeq, hasMore);
	}

}
