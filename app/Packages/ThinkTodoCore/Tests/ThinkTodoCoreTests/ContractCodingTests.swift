import Foundation
import Testing

@testable import ThinkTodoCore

private struct Box: Codable, Equatable {
  var at: Date
}

private let routineUUID = UUID(uuidString: "3F2B8C1E-5A4D-4E6F-9B7A-1C2D3E4F5A6B")!
private let categoryUUID = UUID(uuidString: "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE")!

private func jsonObject(_ data: Data) throws -> [String: Any] {
  try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func encodedString<T: Encodable>(_ value: T) throws -> String {
  String(decoding: try ContractCoding.encoder().encode(value), as: UTF8.self)
}

private func decodeInstant(_ string: String) throws -> Date {
  try ContractCoding.decoder().decode(Box.self, from: Data("{\"at\":\"\(string)\"}".utf8)).at
}

@Suite struct ContractCodingTests {
  // 서버 JsonFormatTest 1: 시각이 같은 문자열로 나온다
  @Test func timestampKeepsSameString() throws {
    let json = """
      {"id":"3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b","name":"집","color":"#F2C94C","sortOrder":0,\
      "createdAt":"2026-11-30T05:04:51.349Z","updatedAt":"2026-11-30T05:04:51.349Z","deletedAt":null}
      """
    let category = try ContractCoding.decoder().decode(Category.self, from: Data(json.utf8))
    let out = try encodedString(category)
    #expect(out.contains("\"createdAt\":\"2026-11-30T05:04:51.349Z\""))
    #expect(out.contains("\"updatedAt\":\"2026-11-30T05:04:51.349Z\""))
    #expect(category.createdAt == Date(timeIntervalSince1970: 1_796_015_091.349))
  }

  // 서버 JsonFormatTest 2: .000Z도 세 자리로 나온다
  @Test func zeroMillisStillHasThreeDigits() throws {
    let out = try encodedString(Box(at: Date(timeIntervalSince1970: 1_796_015_091)))
    #expect(out == "{\"at\":\"2026-11-30T05:04:51.000Z\"}")
    #expect(try encodedString(Box(at: Date(timeIntervalSince1970: 0))) == "{\"at\":\"1970-01-01T00:00:00.000Z\"}")
    #expect(try encodedString(Box(at: Date(timeIntervalSince1970: 0.007))) == "{\"at\":\"1970-01-01T00:00:00.007Z\"}")
  }

  // 서버 JsonFormatTest 3: memo: null이 키째 나온다
  @Test func nullOptionalFieldsAreEncodedAsNullKeys() throws {
    let todo = Todo(
      id: UUID(), date: CalendarDate(year: 2026, month: 12, day: 1), title: "t", memo: nil,
      categoryId: nil, isDone: false, doneAt: nil, sortOrder: 0, routineId: nil,
      createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1))
    let object = try jsonObject(try ContractCoding.encoder().encode(todo))
    for key in ["memo", "categoryId", "doneAt", "routineId", "deletedAt"] {
      #expect(object.keys.contains(key), "\(key) 키가 없다")
      #expect(object[key] is NSNull, "\(key)는 null이어야 한다")
    }

    let category = Category(
      id: UUID(), name: "n", color: "#6FCF97", sortOrder: 0,
      createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1))
    #expect(try jsonObject(try ContractCoding.encoder().encode(category))["deletedAt"] is NSNull)

    let routine = Routine(
      id: UUID(), title: "r", memo: nil, categoryId: nil, weekdays: [1], startDate: CalendarDate(year: 2026, month: 12, day: 1),
      sortOrder: 0, isActive: true, createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1))
    let routineObject = try jsonObject(try ContractCoding.encoder().encode(routine))
    for key in ["memo", "categoryId", "deletedAt"] {
      #expect(routineObject[key] is NSNull, "\(key)는 null이어야 한다")
    }

    let skip = RoutineSkip(
      id: UUID(), routineId: UUID(), date: CalendarDate(year: 2026, month: 12, day: 1),
      createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1))
    #expect(try jsonObject(try ContractCoding.encoder().encode(skip))["deletedAt"] is NSNull)
  }

  // 서버 JsonFormatTest 4: weekdays [1,7] 왕복
  @Test func weekdaysRoundTrip() throws {
    let routine = Routine(
      id: UUID(), title: "주말 청소", memo: "메모", categoryId: categoryUUID, weekdays: [1, 7],
      startDate: try #require(CalendarDate("2026-12-01")), sortOrder: 3, isActive: true,
      createdAt: Date(timeIntervalSince1970: 1_796_015_091.349), updatedAt: Date(timeIntervalSince1970: 1_796_015_092.5))
    let data = try ContractCoding.encoder().encode(routine)
    #expect(String(decoding: data, as: UTF8.self).contains("\"weekdays\":[1,7]"))
    #expect(String(decoding: data, as: UTF8.self).contains("\"startDate\":\"2026-12-01\""))
    #expect(try ContractCoding.decoder().decode(Routine.self, from: data) == routine)
  }

  @Test func uuidEncodesLowercase() throws {
    let todo = Todo(
      id: routineUUID, date: CalendarDate(year: 2026, month: 12, day: 1), title: "t", memo: nil,
      categoryId: categoryUUID, isDone: false, doneAt: nil, sortOrder: 0, routineId: routineUUID,
      createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1))
    let object = try jsonObject(try ContractCoding.encoder().encode(todo))
    #expect(object["id"] as? String == "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b")
    #expect(object["categoryId"] as? String == "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")
    #expect(object["routineId"] as? String == "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b")

    let routine = Routine(
      id: routineUUID, title: "r", memo: nil, categoryId: categoryUUID, weekdays: [1],
      startDate: CalendarDate(year: 2026, month: 12, day: 1), sortOrder: 0, isActive: true,
      createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1))
    let routineObject = try jsonObject(try ContractCoding.encoder().encode(routine))
    #expect(routineObject["id"] as? String == "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b")
    #expect(routineObject["categoryId"] as? String == "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")

    let skip = RoutineSkip(
      id: categoryUUID, routineId: routineUUID, date: CalendarDate(year: 2026, month: 12, day: 1),
      createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1))
    let skipObject = try jsonObject(try ContractCoding.encoder().encode(skip))
    #expect(skipObject["id"] as? String == "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")
    #expect(skipObject["routineId"] as? String == "3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b")

    let category = Category(
      id: categoryUUID, name: "n", color: "#F2C94C", sortOrder: 0,
      createdAt: Date(timeIntervalSince1970: 1), updatedAt: Date(timeIntervalSince1970: 1))
    #expect(try jsonObject(try ContractCoding.encoder().encode(category))["id"] as? String == "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")
  }

  @Test func truncatedToMillisDropsSubMillis() {
    let truncated = ContractCoding.truncatedToMillis(Date(timeIntervalSince1970: 1_796_015_091.3499))
    #expect(truncated == Date(timeIntervalSince1970: 1_796_015_091.349))
    #expect(ContractCoding.truncatedToMillis(Date(timeIntervalSince1970: 1.0009)) == Date(timeIntervalSince1970: 1.0))
    #expect(ContractCoding.truncatedToMillis(Date(timeIntervalSince1970: 1.0004)) == Date(timeIntervalSince1970: 1.0))
    #expect(ContractCoding.truncatedToMillis(Date(timeIntervalSince1970: 1.0)) == Date(timeIntervalSince1970: 1.0))
    // 이미 밀리초인 값은 그대로(멱등)
    #expect(ContractCoding.truncatedToMillis(truncated) == truncated)
    // 에포크 이전도 아래쪽(더 과거)으로 자른다
    #expect(ContractCoding.truncatedToMillis(Date(timeIntervalSince1970: -0.0005)) == Date(timeIntervalSince1970: -0.001))
  }

  @Test func encoderTruncatesSubMillisInsteadOfRounding() throws {
    let out = try encodedString(Box(at: Date(timeIntervalSince1970: 1_796_015_091.3499)))
    #expect(out == "{\"at\":\"2026-11-30T05:04:51.349Z\"}")
  }

  // Date는 Double이라 .349가 .348999…로 저장될 수 있다. 모든 밀리초에서 문자열이 그대로 돌아와야 한다.
  @Test func everyMillisecondRoundTripsToSameString() throws {
    let bases = [
      "1970-01-01T00:00:00", "2000-02-29T23:59:59", "2026-11-30T05:04:51",
      "2026-12-31T23:59:59", "2099-12-31T23:59:59", "1969-12-31T23:59:59",
    ]
    for base in bases {
      for ms in 0..<1000 {
        let string = base + "." + String(format: "%03d", ms) + "Z"
        let date = try decodeInstant(string)
        #expect(ContractCoding.truncatedToMillis(date) == date, "\(string) truncated")
        let out = try encodedString(Box(at: date))
        #expect(out == "{\"at\":\"\(string)\"}", "\(string) -> \(out)")
      }
    }
  }

  @Test func decodingRejectsNonContractTimestamps() {
    for bad in [
      "2026-11-30T05:04:51Z", "2026-11-30T05:04:51.34Z", "2026-11-30T05:04:51.3490Z",
      "2026-11-30T05:04:51.349+00:00", "2026-11-30T05:04:51.349z", "2026-11-30 05:04:51.349Z",
      "2026-11-30T24:00:00.000Z", "2026-11-30T05:60:00.000Z", "2026-11-30T05:04:60.000Z",
      "2026-02-30T05:04:51.349Z", "", "2026-11-30",
    ] {
      #expect(throws: DecodingError.self, "\(bad)") { try decodeInstant(bad) }
    }
  }

  // 계약 1장: 연도는 0001~9999. 0000은 윤년이라 달력으로는 있지만 받지 않는다(서버도 거절한다).
  @Test func decodingRejectsYearZero() throws {
    for bad in ["0000-01-01T00:00:00.000Z", "0000-02-29T12:00:00.000Z", "0000-12-31T23:59:59.999Z"] {
      #expect(throws: DecodingError.self, "\(bad)") { try decodeInstant(bad) }
    }
    // 경계는 받는다.
    #expect(try decodeInstant("0001-01-01T00:00:00.000Z") == Date(timeIntervalSince1970: -62_135_596_800))
    #expect(try decodeInstant("9999-12-31T23:59:59.999Z") == Date(timeIntervalSince1970: 253_402_300_799.999))
  }

  @Test func contractRangeCoversYears1Through9999() {
    #expect(ContractCoding.isInContractRange(Date(timeIntervalSince1970: -62_135_596_800)))
    #expect(ContractCoding.isInContractRange(Date(timeIntervalSince1970: 253_402_300_799.999)))
    #expect(!ContractCoding.isInContractRange(Date(timeIntervalSince1970: -62_135_596_800.001)))
    #expect(!ContractCoding.isInContractRange(Date(timeIntervalSince1970: 253_402_300_800)))
    #expect(!ContractCoding.isInContractRange(Date(timeIntervalSince1970: -1e15)))
    #expect(!ContractCoding.isInContractRange(Date(timeIntervalSince1970: 1e15)))
    #expect(!ContractCoding.isInContractRange(Date(timeIntervalSince1970: .nan)))
    #expect(!ContractCoding.isInContractRange(Date(timeIntervalSince1970: .infinity)))
  }

  @Test func decodingDoesNotRejectServerSideConstraintViolations() throws {
    // weekdays, color, 문자열 길이, isDone/doneAt 불변식은 서버가 검증한다. 코어는 거절하지 않는다.
    let json = """
      {"id":"3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b","title":"","memo":null,"categoryId":null,\
      "weekdays":[7,1,1],"startDate":"2026-12-01","sortOrder":0,"isActive":true,\
      "createdAt":"2026-11-30T05:04:51.349Z","updatedAt":"2026-11-30T05:04:51.349Z","deletedAt":null}
      """
    let routine = try ContractCoding.decoder().decode(Routine.self, from: Data(json.utf8))
    #expect(routine.weekdays == [7, 1, 1])
    #expect(routine.title == "")
  }

  @Test func decodingToleratesMissingNullableKeys() throws {
    let json = """
      {"id":"3f2b8c1e-5a4d-4e6f-9b7a-1c2d3e4f5a6b","date":"2026-12-01","title":"t","isDone":true,\
      "doneAt":"2026-12-01T01:00:00.000Z","sortOrder":2,\
      "createdAt":"2026-11-30T05:04:51.349Z","updatedAt":"2026-11-30T05:04:51.349Z"}
      """
    let todo = try ContractCoding.decoder().decode(Todo.self, from: Data(json.utf8))
    #expect(todo.memo == nil)
    #expect(todo.categoryId == nil)
    #expect(todo.routineId == nil)
    #expect(todo.deletedAt == nil)
    #expect(todo.doneAt == Date(timeIntervalSince1970: 1_796_086_800))
  }

  @Test func timestampFieldsEncodeAsContractStrings() throws {
    let todo = Todo(
      id: UUID(), date: CalendarDate(year: 2026, month: 12, day: 1), title: "t", memo: "m",
      categoryId: nil, isDone: true, doneAt: Date(timeIntervalSince1970: 1_796_015_091.349), sortOrder: 0,
      routineId: nil, createdAt: Date(timeIntervalSince1970: 1_796_015_091), updatedAt: Date(timeIntervalSince1970: 1_796_015_092),
      deletedAt: Date(timeIntervalSince1970: 1_796_015_093.001))
    let object = try jsonObject(try ContractCoding.encoder().encode(todo))
    #expect(object["doneAt"] as? String == "2026-11-30T05:04:51.349Z")
    #expect(object["createdAt"] as? String == "2026-11-30T05:04:51.000Z")
    #expect(object["updatedAt"] as? String == "2026-11-30T05:04:52.000Z")
    #expect(object["deletedAt"] as? String == "2026-11-30T05:04:53.001Z")
    #expect(object["date"] as? String == "2026-12-01")
    #expect(object["isDone"] as? Bool == true)
    #expect(try ContractCoding.decoder().decode(Todo.self, from: ContractCoding.encoder().encode(todo)) == todo)
  }

  @Test func allRecordTypesRoundTrip() throws {
    let now = Date(timeIntervalSince1970: 1_796_015_091.349)
    let category = Category(id: UUID(), name: "집", color: "#F2C94C", sortOrder: 1, createdAt: now, updatedAt: now, deletedAt: now)
    let skip = RoutineSkip(id: UUID(), routineId: UUID(), date: CalendarDate(year: 2026, month: 12, day: 1), createdAt: now, updatedAt: now)
    let todo = Todo(
      id: UUID(), date: CalendarDate(year: 2026, month: 12, day: 1), title: "t", memo: "m", categoryId: UUID(), isDone: false,
      doneAt: nil, sortOrder: 9, routineId: UUID(), createdAt: now, updatedAt: now)
    #expect(try ContractCoding.decoder().decode(Category.self, from: ContractCoding.encoder().encode(category)) == category)
    #expect(try ContractCoding.decoder().decode(RoutineSkip.self, from: ContractCoding.encoder().encode(skip)) == skip)
    #expect(try ContractCoding.decoder().decode(Todo.self, from: ContractCoding.encoder().encode(todo)) == todo)
  }

  @Test func recordTypesMatchContractNames() {
    #expect(Category.recordType == .category)
    #expect(Todo.recordType == .todo)
    #expect(Routine.recordType == .routine)
    #expect(RoutineSkip.recordType == .routineSkip)
    #expect(RecordType.routineSkip.rawValue == "routineSkip")
    #expect(RecordType.category.rawValue == "category")
  }
}
