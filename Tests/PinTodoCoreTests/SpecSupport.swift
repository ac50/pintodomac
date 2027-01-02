import Foundation
import XCTest
import PinTodoCore

/// The verbatim copy of pintodoserver/spec-tests inside the test bundle.
let specDirectory: URL = Bundle.module.url(forResource: "spec-tests", withExtension: nil)!

/// The files this client runs (design 5.14). merge.json is the server's.
let clientSpecFiles: [String] = [
    "times.json", "records.json", "positions.json", "placement.json", "toggle.json",
    "edits.json", "days.json", "dayclose.json", "exchanges.json", "alerts.json",
    "display.json", "overlay.json", "export.json", "completions.json", "history.json", "timechoices.json",
]

struct SpecError: Error, CustomStringConvertible {
    let description: String
}

struct SpecCase {
    let file: String
    let name: String
    let json: [String: Any]

    /// "<file> — <name>": every assertion message starts with it, so CI's error lines name the case.
    var label: String { "\(file) — \(name)" }

    /// The value under `key`; a missing key throws SpecError.
    func value(_ key: String) throws -> Any {
        guard let found = json[key] else { throw SpecError(description: "missing key \"\(key)\"") }
        return found
    }
}

/// Reads one spec file as a JSON object, keeping the records as plain dictionaries so tests can hand them
/// to Core's strict reader unchanged.
private func specObject(_ file: String) throws -> [String: Any] {
    let data = try Data(contentsOf: specDirectory.appendingPathComponent(file))
    guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        throw SpecError(description: "\(file): top level is not an object")
    }
    guard object["file"] as? String == file else {
        throw SpecError(description: "\(file): \"file\" is \(String(describing: object["file"]))")
    }
    guard (object["version"] as? NSNumber)?.intValue == 1 else {
        throw SpecError(description: "\(file): \"version\" is not 1")
    }
    return object
}

/// The "cases" of one file, after checking that "file" equals the file name and "version" is 1.
func specCases(_ file: String) throws -> [[String: Any]] {
    guard let cases = try specObject(file)["cases"] as? [[String: Any]] else {
        throw SpecError(description: "\(file): \"cases\" is not an array of objects")
    }
    return cases
}

/// Runs `body` once per case. A throw becomes XCTFail("\(label): \(error)"). At the end asserts that
/// the number of cases run equals the length of "cases".
func runCases(_ file: String, _ body: (SpecCase) throws -> Void) {
    let cases: [[String: Any]]
    do {
        cases = try specCases(file)
    } catch {
        XCTFail("\(file): \(error)")
        return
    }
    var ran = 0
    for json in cases {
        let item = SpecCase(file: file, name: json["name"] as? String ?? "?", json: json)
        do {
            try body(item)
        } catch {
            XCTFail("\(item.label): \(error)")
        }
        ran += 1
    }
    XCTAssertEqual(ran, cases.count, "\(file): cases run")
}

/// A Gregorian calendar in the case's IANA zone ("Asia/Shanghai"); throws when the zone is unknown.
func specCalendar(_ zone: Any) throws -> Calendar {
    guard let name = zone as? String, let timeZone = TimeZone(identifier: name) else {
        throw SpecError(description: "unknown time zone \(zone)")
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    return calendar
}

/// A time string read by WireTime.parse; throws SpecError otherwise.
func specTime(_ value: Any) throws -> Date {
    guard let text = value as? String, let time = WireTime.parse(text) else {
        throw SpecError(description: "not a time: \(value)")
    }
    return time
}

/// The todos under a case key, each read by Core's strict reader; nil, a missing key or null is none.
func specTodos(_ value: Any?) throws -> [Todo] {
    return try specRecords(value).map { try Todo(wire: $0) }
}

/// The result rows under a case key, each read by Core's strict reader; nil, a missing key or null is none.
func specResults(_ value: Any?) throws -> [DayResult] {
    return try specRecords(value).map { try DayResult(wire: $0) }
}

private func specRecords(_ value: Any?) throws -> [Any] {
    guard let value, !(value is NSNull) else { return [] }
    guard let records = value as? [Any] else { throw SpecError(description: "records are not an array: \(value)") }
    return records
}

/// An id as the spec files write it; throws SpecError for anything that is not a UUID string.
func specId(_ value: Any?) throws -> UUID {
    guard let text = value as? String, let id = UUID(uuidString: text) else {
        throw SpecError(description: "not an id: \(String(describing: value))")
    }
    return id
}

/// A list of ids; nil or a missing key is none.
func specIds(_ value: Any?) throws -> [UUID] {
    guard let value, !(value is NSNull) else { return [] }
    guard let items = value as? [Any] else { throw SpecError(description: "ids are not an array: \(value)") }
    return try items.map { try specId($0) }
}

/// The board of an operation case (format doc section 3.6): todos, results, and clock as state.clock.
func specBoard(_ c: SpecCase) throws -> Board {
    guard let clock = (try c.value("clock") as? NSNumber)?.int64Value else {
        throw SpecError(description: "clock is not a number")
    }
    return Board(todos: try specTodos(c.json["todos"]), results: try specResults(c.json["results"]),
                 state: DeviceState(clock: clock))
}

/// Format doc section 1: exactly the records in expect.changedTodos / changedResults differ from `before`
/// (or are new) and each equals its expected form; untouched ones are unchanged; expect.clock matches.
func assertChanged(_ c: SpecCase, before: Board, after: Board) throws {
    let expect = try c.value("expect") as? [String: Any] ?? [:]
    let expectedTodos = try specTodos(expect["changedTodos"])
    let expectedResults = try specResults(expect["changedResults"])

    let oldTodos = Dictionary(before.todos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    let changedTodos = after.todos.filter { oldTodos[$0.id] != $0 }
    XCTAssertEqual(changedTodos.map(\.id.uuidString).sorted(), expectedTodos.map(\.id.uuidString).sorted(),
                   "\(c.label): changed todos")
    for expected in expectedTodos {
        XCTAssertEqual(after.todo(expected.id), expected, "\(c.label): todo \(expected.id)")
    }
    XCTAssertEqual(after.todos.count, before.todos.count + changedTodos.filter { oldTodos[$0.id] == nil }.count,
                   "\(c.label): no todo lost")

    let oldResults = Dictionary(before.results.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    let changedResults = after.results.filter { oldResults[$0.key] != $0 }
    XCTAssertEqual(changedResults.map { "\($0.todoId.uuidString) \($0.day)" }.sorted(),
                   expectedResults.map { "\($0.todoId.uuidString) \($0.day)" }.sorted(), "\(c.label): changed results")
    for expected in expectedResults {
        XCTAssertEqual(after.results.first { $0.key == expected.key }, expected,
                       "\(c.label): result \(expected.todoId) \(expected.day)")
    }
    XCTAssertEqual(after.results.count, before.results.count + changedResults.filter { oldResults[$0.key] == nil }.count,
                   "\(c.label): no result lost")

    guard let clock = (expect["clock"] as? NSNumber)?.int64Value else {
        throw SpecError(description: "expect.clock is not a number")
    }
    XCTAssertEqual(after.state.clock, clock, "\(c.label): clock")
}
