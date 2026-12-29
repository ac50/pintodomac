import XCTest
import PinTodoCore

final class RecordSpecTests: XCTestCase {
    func testRecords() {
        runCases("records.json") { c in
            let kind = try c.value("kind") as? String
            guard kind == "todo" || kind == "result" else { throw SpecError(description: "unknown kind") }
            let json = try c.value("json")
            let written = { () throws -> [String: Any] in
                if kind == "todo" { return try Todo(wire: json).wire(local: false) }
                return try DayResult(wire: json).wire(local: false)
            }
            if try c.value("valid") as? Bool == true {
                XCTAssertEqual(try Wire.data(written()), try Wire.data(c.value("canonical")), c.label)
            } else {
                XCTAssertThrowsError(try written(), c.label)
            }
        }
    }
}

final class RecordTests: XCTestCase {
    func testLocalFormCarriesPendingAndRejected() throws {
        var todo = Todo(title: "运动", createdAt: at("2026-12-12 09:00"))
        todo.pending = [.urgency, .title]
        todo.rejected = true
        let local = todo.wire(local: true)
        XCTAssertEqual(local["pending"] as? [String], ["title", "urgency"])
        XCTAssertEqual(local["rejected"] as? Bool, true)
        XCTAssertNil(todo.wire(local: false)["pending"])
        XCTAssertEqual(try Todo(wire: local), todo)
    }

    func testEveryKeyIsWrittenAndNullsAreExplicit() {
        let wire = Todo(title: "a").wire(local: false)
        XCTAssertEqual(wire.count, 12)
        XCTAssertTrue(wire["remindAt"] is NSNull)
        XCTAssertEqual((wire["stamps"] as? [String: Any])?.count, 9)
    }

    func testNumbersAndBooleansAreNotInterchangeable() {
        var json = Todo(title: "a").wire(local: false)
        json["isDaily"] = 1
        XCTAssertThrowsError(try Todo(wire: json))
        json["isDaily"] = false
        json["urgency"] = true
        XCTAssertThrowsError(try Todo(wire: json))
    }
}
