package com.thinktodo;

import static org.assertj.core.api.Assertions.assertThat;

import java.util.List;

import org.junit.jupiter.api.MethodOrderer;
import org.junit.jupiter.api.Order;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestMethodOrder;

/** V1__init.sql이 계약 2장 필드와 계획의 스키마 규칙대로 만들어졌는지 확인한다. */
@TestMethodOrder(MethodOrderer.OrderAnnotation.class)
class SchemaTest extends IntegrationTestBase {

	private List<String> columns(String table) {
		return jdbc.sql("""
				select a.attname || ' ' || format_type(a.atttypid, a.atttypmod)
				       || case when a.attnotnull then ' not null' else '' end
				from pg_attribute a
				where a.attrelid = cast(:table as regclass) and a.attnum > 0 and not a.attisdropped
				""")
				.param("table", table)
				.query(String.class)
				.list();
	}

	@Test
	void categoriesColumns() {
		assertThat(columns("categories")).containsExactlyInAnyOrder(
				"id uuid not null",
				"created_at timestamp(3) with time zone not null",
				"updated_at timestamp(3) with time zone not null",
				"deleted_at timestamp(3) with time zone",
				"server_seq bigint not null",
				"name text not null",
				"color text not null",
				"sort_order integer not null");
	}

	@Test
	void todosColumns() {
		assertThat(columns("todos")).containsExactlyInAnyOrder(
				"id uuid not null",
				"created_at timestamp(3) with time zone not null",
				"updated_at timestamp(3) with time zone not null",
				"deleted_at timestamp(3) with time zone",
				"server_seq bigint not null",
				"date date not null",
				"title text not null",
				"memo text",
				"category_id uuid",
				"is_done boolean not null",
				"done_at timestamp(3) with time zone",
				"sort_order integer not null",
				"routine_id uuid");
	}

	@Test
	void routinesColumns() {
		assertThat(columns("routines")).containsExactlyInAnyOrder(
				"id uuid not null",
				"created_at timestamp(3) with time zone not null",
				"updated_at timestamp(3) with time zone not null",
				"deleted_at timestamp(3) with time zone",
				"server_seq bigint not null",
				"title text not null",
				"memo text",
				"category_id uuid",
				"weekdays smallint[] not null",
				"start_date date not null",
				"sort_order integer not null",
				"is_active boolean not null");
	}

	@Test
	void routineSkipsColumns() {
		assertThat(columns("routine_skips")).containsExactlyInAnyOrder(
				"id uuid not null",
				"created_at timestamp(3) with time zone not null",
				"updated_at timestamp(3) with time zone not null",
				"deleted_at timestamp(3) with time zone",
				"server_seq bigint not null",
				"routine_id uuid not null",
				"date date not null");
	}

	@Test
	void refreshTokensTableIsDropped() {
		// V2__drop_refresh_tokens.sql. 로그인을 없앴으니 인증 전용 테이블이 스키마에 남지 않는다.
		Boolean tableIsGone = jdbc.sql("select to_regclass('refresh_tokens') is null").query(Boolean.class).single();
		Integer migrations = jdbc.sql("select count(*) from flyway_schema_history where version = '2' and success")
				.query(Integer.class)
				.single();

		assertThat(tableIsGone).isTrue();
		assertThat(migrations).isEqualTo(1);
	}

	@Test
	void primaryKeys() {
		List<String> primaryKeys = jdbc.sql("""
				select tc.table_name || '.' || kcu.column_name
				from information_schema.table_constraints tc
				join information_schema.key_column_usage kcu
				  on kcu.constraint_name = tc.constraint_name
				 and kcu.table_schema = tc.table_schema
				 and kcu.table_name = tc.table_name
				where tc.constraint_type = 'PRIMARY KEY' and tc.table_schema = current_schema()
				  and tc.table_name <> 'flyway_schema_history'
				""")
				.query(String.class)
				.list();

		assertThat(primaryKeys).containsExactlyInAnyOrder(
				"categories.id", "todos.id", "routines.id", "routine_skips.id");
	}

	@Test
	void noForeignKeys() {
		// 계약 2장: 참조 대상이 아직 안 올라왔거나 삭제된 상태로도 레코드가 도착할 수 있다.
		Integer foreignKeys = jdbc.sql("""
				select count(*) from information_schema.table_constraints
				where constraint_type = 'FOREIGN KEY' and table_schema = current_schema()
				""")
				.query(Integer.class)
				.single();

		assertThat(foreignKeys).isZero();
	}

	@Test
	void serverSeqIsASharedBigintSequenceWithAnIndexPerSyncTable() {
		String sequenceType = jdbc.sql("""
				select data_type from information_schema.sequences
				where sequence_name = 'server_seq' and sequence_schema = current_schema()
				""")
				.query(String.class)
				.single();
		List<String> indexedTables = jdbc.sql("""
				select tablename from pg_indexes
				where schemaname = current_schema() and indexdef like '%(server_seq)'
				""")
				.query(String.class)
				.list();

		assertThat(sequenceType).isEqualTo("bigint");
		assertThat(indexedTables).containsExactlyInAnyOrder("categories", "todos", "routines", "routine_skips");
	}

	@Test
	@Order(1)
	void insertsARowForTheCleanupCheck() {
		jdbc.sql("""
				insert into categories (id, created_at, updated_at, server_seq, name, color, sort_order)
				values (gen_random_uuid(), now(), now(), nextval('server_seq'), 'cleanup', '#F2C94C', 0)
				""").update();

		assertThat(jdbc.sql("select count(*) from categories").query(Integer.class).single()).isEqualTo(1);
	}

	@Test
	@Order(2)
	void tablesAreEmptyAgainBeforeTheNextTest() {
		assertThat(jdbc.sql("select count(*) from categories").query(Integer.class).single()).isZero();
	}

}
