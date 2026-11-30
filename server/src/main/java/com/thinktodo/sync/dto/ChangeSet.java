package com.thinktodo.sync.dto;

import java.util.List;

/** push 요청과 pull 응답이 같이 쓰는 네 종류 묶음. 네 키는 항상 있고 비어 있으면 빈 배열이다. */
public record ChangeSet(
		List<CategoryDto> categories,
		List<TodoDto> todos,
		List<RoutineDto> routines,
		List<RoutineSkipDto> routineSkips) {
}
