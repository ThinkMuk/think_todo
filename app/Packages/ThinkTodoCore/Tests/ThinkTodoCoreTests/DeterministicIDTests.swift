import Foundation
import Testing

@testable import ThinkTodoCore

@Suite struct DeterministicIDTests {
  private let routineId = UUID(uuidString: "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b")!
  private let day = CalendarDate("2026-12-01")!

  // 계약 3장 검증값
  @Test func routineTodoMatchesContractVector() {
    let id = DeterministicID.routineTodo(routineId: routineId, date: day)
    #expect(id == UUID(uuidString: "bf84153c-1d2b-50b8-acf4-221ed950b28f"))
    #expect(id.uuidString.lowercased() == "bf84153c-1d2b-50b8-acf4-221ed950b28f")
  }

  @Test func routineSkipMatchesContractVector() {
    let id = DeterministicID.routineSkip(routineId: routineId, date: day)
    #expect(id == UUID(uuidString: "5de3893f-5225-56d7-83f0-7241ad397270"))
  }

  @Test func idsAreStableAndDistinguishKindAndDate() {
    let todo = DeterministicID.routineTodo(routineId: routineId, date: day)
    #expect(todo == DeterministicID.routineTodo(routineId: routineId, date: CalendarDate(year: 2026, month: 12, day: 1)))
    #expect(todo != DeterministicID.routineSkip(routineId: routineId, date: day))
    #expect(todo != DeterministicID.routineTodo(routineId: routineId, date: day.adding(days: 1)))
    #expect(todo != DeterministicID.routineTodo(routineId: UUID(), date: day))
  }

  @Test func versionAndVariantBitsAreSet() {
    for offset in 0..<20 {
      let uuid = DeterministicID.routineTodo(routineId: routineId, date: day.adding(days: offset)).uuid
      #expect(uuid.6 >> 4 == 5)
      #expect(uuid.8 >> 6 == 0b10)
    }
  }
}
