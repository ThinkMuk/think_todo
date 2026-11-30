package com.thinktodo.sync;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Instant;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.time.ZoneOffset;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import java.util.function.Function;

import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import com.thinktodo.sync.dto.CategoryDto;
import com.thinktodo.sync.dto.RoutineDto;
import com.thinktodo.sync.dto.RoutineSkipDto;
import com.thinktodo.sync.dto.SyncRecord;
import com.thinktodo.sync.dto.TodoDto;

/**
 * 네 테이블 읽기·쓰기. 병합 판단은 하지 않는다(호출자가 {@link MergeRule}로 정한다).
 * {@code server_seq}는 기본값이 없어서, 저장할 때마다 {@code nextval('server_seq')}로 직접 매긴다.
 */
@Repository
public class SyncRepository {

	/** push끼리 직렬화하는 트랜잭션 수준 권고 잠금의 키. 앱 안에서 이 잠금은 이 하나뿐이다. */
	public static final long ADVISORY_LOCK_KEY = 0x7468696E6B746F64L;

	/** 변경 번호가 붙은 레코드. pull이 네 테이블을 변경 번호 순으로 합칠 때 쓴다. */
	public record Sequenced<T extends SyncRecord>(long serverSeq, T record) {
	}

	private static final String CATEGORY_COLUMNS = "id, created_at, updated_at, deleted_at, name, color, sort_order";
	private static final String TODO_COLUMNS = "id, created_at, updated_at, deleted_at, date, title, memo, category_id,"
			+ " is_done, done_at, sort_order, routine_id";
	private static final String ROUTINE_COLUMNS = "id, created_at, updated_at, deleted_at, title, memo, category_id,"
			+ " weekdays, start_date, sort_order, is_active";
	private static final String ROUTINE_SKIP_COLUMNS = "id, created_at, updated_at, deleted_at, routine_id, date";

	private static final RowMapper<CategoryDto> CATEGORY = (rs, n) -> new CategoryDto(
			uuid(rs, "id"), instant(rs, "created_at"), instant(rs, "updated_at"), instant(rs, "deleted_at"),
			rs.getString("name"), rs.getString("color"), rs.getInt("sort_order"));

	private static final RowMapper<TodoDto> TODO = (rs, n) -> new TodoDto(
			uuid(rs, "id"), instant(rs, "created_at"), instant(rs, "updated_at"), instant(rs, "deleted_at"),
			date(rs, "date"), rs.getString("title"), rs.getString("memo"), uuid(rs, "category_id"),
			rs.getBoolean("is_done"), instant(rs, "done_at"), rs.getInt("sort_order"), uuid(rs, "routine_id"));

	private static final RowMapper<RoutineDto> ROUTINE = (rs, n) -> new RoutineDto(
			uuid(rs, "id"), instant(rs, "created_at"), instant(rs, "updated_at"), instant(rs, "deleted_at"),
			rs.getString("title"), rs.getString("memo"), uuid(rs, "category_id"), weekdays(rs, "weekdays"),
			date(rs, "start_date"), rs.getInt("sort_order"), rs.getBoolean("is_active"));

	private static final RowMapper<RoutineSkipDto> ROUTINE_SKIP = (rs, n) -> new RoutineSkipDto(
			uuid(rs, "id"), instant(rs, "created_at"), instant(rs, "updated_at"), instant(rs, "deleted_at"),
			uuid(rs, "routine_id"), date(rs, "date"));

	private final JdbcClient jdbc;

	public SyncRepository(JdbcClient jdbc) {
		this.jdbc = jdbc;
	}

	/**
	 * 트랜잭션이 끝날 때까지 푸는 잠금. 변경 번호 순서와 커밋 순서가 어긋나면 pull이 중간 번호를 건너뛰어
	 * 그 변경을 영영 놓친다. push를 한 줄로 세우면 번호 순서가 곧 커밋 순서가 된다.
	 */
	public void lockPush() {
		jdbc.sql("select pg_advisory_xact_lock(:key)")
				.param("key", ADVISORY_LOCK_KEY)
				.query((rs, n) -> 1)
				.list();
	}

	public Optional<SyncRecord> find(RecordType type, UUID id) {
		return switch (type) {
			case CATEGORY -> findOne("categories", CATEGORY_COLUMNS, CATEGORY, id);
			case TODO -> findOne("todos", TODO_COLUMNS, TODO, id);
			case ROUTINE -> findOne("routines", ROUTINE_COLUMNS, ROUTINE, id);
			case ROUTINE_SKIP -> findOne("routine_skips", ROUTINE_SKIP_COLUMNS, ROUTINE_SKIP, id);
		};
	}

	private <T extends SyncRecord> Optional<SyncRecord> findOne(String table, String columns, RowMapper<T> mapper,
			UUID id) {
		return jdbc.sql("select " + columns + " from " + table + " where id = :id")
				.param("id", id)
				.query(mapper)
				.optional()
				.map(Function.<SyncRecord>identity());
	}

	/** 같은 id가 있으면 통째로 바꾼다. 변경 번호는 새로 매긴다. */
	public void save(SyncRecord record) {
		switch (record) {
			case CategoryDto c -> jdbc.sql("""
					insert into categories (id, created_at, updated_at, deleted_at, server_seq, name, color, sort_order)
					values (:id, :createdAt, :updatedAt, :deletedAt, nextval('server_seq'), :name, :color, :sortOrder)
					on conflict (id) do update set
					  created_at = excluded.created_at, updated_at = excluded.updated_at,
					  deleted_at = excluded.deleted_at, server_seq = excluded.server_seq,
					  name = excluded.name, color = excluded.color, sort_order = excluded.sort_order
					""")
					.param("id", c.id())
					.param("createdAt", utc(c.createdAt()))
					.param("updatedAt", utc(c.updatedAt()))
					.param("deletedAt", utc(c.deletedAt()))
					.param("name", c.name())
					.param("color", c.color())
					.param("sortOrder", c.sortOrder())
					.update();
			case TodoDto t -> jdbc.sql("""
					insert into todos (id, created_at, updated_at, deleted_at, server_seq, date, title, memo,
					  category_id, is_done, done_at, sort_order, routine_id)
					values (:id, :createdAt, :updatedAt, :deletedAt, nextval('server_seq'), :date, :title, :memo,
					  :categoryId, :isDone, :doneAt, :sortOrder, :routineId)
					on conflict (id) do update set
					  created_at = excluded.created_at, updated_at = excluded.updated_at,
					  deleted_at = excluded.deleted_at, server_seq = excluded.server_seq,
					  date = excluded.date, title = excluded.title, memo = excluded.memo,
					  category_id = excluded.category_id, is_done = excluded.is_done, done_at = excluded.done_at,
					  sort_order = excluded.sort_order, routine_id = excluded.routine_id
					""")
					.param("id", t.id())
					.param("createdAt", utc(t.createdAt()))
					.param("updatedAt", utc(t.updatedAt()))
					.param("deletedAt", utc(t.deletedAt()))
					.param("date", t.date())
					.param("title", t.title())
					.param("memo", t.memo())
					.param("categoryId", t.categoryId())
					.param("isDone", t.isDone())
					.param("doneAt", utc(t.doneAt()))
					.param("sortOrder", t.sortOrder())
					.param("routineId", t.routineId())
					.update();
			case RoutineDto r -> jdbc.sql("""
					insert into routines (id, created_at, updated_at, deleted_at, server_seq, title, memo, category_id,
					  weekdays, start_date, sort_order, is_active)
					values (:id, :createdAt, :updatedAt, :deletedAt, nextval('server_seq'), :title, :memo, :categoryId,
					  cast(:weekdays as smallint[]), :startDate, :sortOrder, :isActive)
					on conflict (id) do update set
					  created_at = excluded.created_at, updated_at = excluded.updated_at,
					  deleted_at = excluded.deleted_at, server_seq = excluded.server_seq,
					  title = excluded.title, memo = excluded.memo, category_id = excluded.category_id,
					  weekdays = excluded.weekdays, start_date = excluded.start_date,
					  sort_order = excluded.sort_order, is_active = excluded.is_active
					""")
					.param("id", r.id())
					.param("createdAt", utc(r.createdAt()))
					.param("updatedAt", utc(r.updatedAt()))
					.param("deletedAt", utc(r.deletedAt()))
					.param("title", r.title())
					.param("memo", r.memo())
					.param("categoryId", r.categoryId())
					.param("weekdays", arrayLiteral(r.weekdays()))
					.param("startDate", r.startDate())
					.param("sortOrder", r.sortOrder())
					.param("isActive", r.isActive())
					.update();
			case RoutineSkipDto s -> jdbc.sql("""
					insert into routine_skips (id, created_at, updated_at, deleted_at, server_seq, routine_id, date)
					values (:id, :createdAt, :updatedAt, :deletedAt, nextval('server_seq'), :routineId, :date)
					on conflict (id) do update set
					  created_at = excluded.created_at, updated_at = excluded.updated_at,
					  deleted_at = excluded.deleted_at, server_seq = excluded.server_seq,
					  routine_id = excluded.routine_id, date = excluded.date
					""")
					.param("id", s.id())
					.param("createdAt", utc(s.createdAt()))
					.param("updatedAt", utc(s.updatedAt()))
					.param("deletedAt", utc(s.deletedAt()))
					.param("routineId", s.routineId())
					.param("date", s.date())
					.update();
		}
	}

	/** 네 테이블 전체에서 가장 큰 변경 번호. 레코드가 하나도 없으면 0. */
	public long latestSeq() {
		return jdbc.sql("""
				select coalesce(max(seq), 0) from (
				  select max(server_seq) as seq from categories
				  union all select max(server_seq) from todos
				  union all select max(server_seq) from routines
				  union all select max(server_seq) from routine_skips) latest
				""")
				.query(Long.class)
				.single();
	}

	public List<Sequenced<CategoryDto>> categoriesAfter(long since, int limit) {
		return after("categories", CATEGORY_COLUMNS, CATEGORY, since, limit);
	}

	public List<Sequenced<TodoDto>> todosAfter(long since, int limit) {
		return after("todos", TODO_COLUMNS, TODO, since, limit);
	}

	public List<Sequenced<RoutineDto>> routinesAfter(long since, int limit) {
		return after("routines", ROUTINE_COLUMNS, ROUTINE, since, limit);
	}

	public List<Sequenced<RoutineSkipDto>> routineSkipsAfter(long since, int limit) {
		return after("routine_skips", ROUTINE_SKIP_COLUMNS, ROUTINE_SKIP, since, limit);
	}

	private <T extends SyncRecord> List<Sequenced<T>> after(String table, String columns, RowMapper<T> mapper,
			long since, int limit) {
		return jdbc.sql("select server_seq, " + columns + " from " + table
				+ " where server_seq > :since order by server_seq limit :limit")
				.param("since", since)
				.param("limit", limit)
				.query((rs, n) -> new Sequenced<>(rs.getLong("server_seq"), mapper.mapRow(rs, n)))
				.list();
	}

	private static OffsetDateTime utc(Instant instant) {
		return instant == null ? null : OffsetDateTime.ofInstant(instant, ZoneOffset.UTC);
	}

	/** smallint[] 열에 넣을 PostgreSQL 배열 리터럴({@code {1,7}}). 값이 검증된 정수라서 이스케이프가 필요 없다. */
	private static String arrayLiteral(List<Integer> values) {
		StringBuilder literal = new StringBuilder("{");
		for (int i = 0; i < values.size(); i++) {
			if (i > 0) {
				literal.append(',');
			}
			literal.append(values.get(i));
		}
		return literal.append('}').toString();
	}

	private static UUID uuid(ResultSet rs, String column) throws SQLException {
		return rs.getObject(column, UUID.class);
	}

	private static Instant instant(ResultSet rs, String column) throws SQLException {
		OffsetDateTime value = rs.getObject(column, OffsetDateTime.class);
		return value == null ? null : value.toInstant();
	}

	private static LocalDate date(ResultSet rs, String column) throws SQLException {
		return rs.getObject(column, LocalDate.class);
	}

	private static List<Integer> weekdays(ResultSet rs, String column) throws SQLException {
		Object[] raw = (Object[]) rs.getArray(column).getArray();
		List<Integer> days = new ArrayList<>(raw.length);
		for (Object day : raw) {
			days.add(((Number) day).intValue());
		}
		return days;
	}

}
