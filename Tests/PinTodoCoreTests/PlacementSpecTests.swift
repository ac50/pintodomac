import XCTest
import PinTodoCore

final class PlacementSpecTests: XCTestCase {
    func testPlacement() {
        runCases("placement.json") { c in
            let now = try specTime(c.value("now")), calendar = try specCalendar(c.value("zone"))
            let before = try specBoard(c)
            var after = before
            let op = try c.value("op") as? [String: Any] ?? [:]
            guard op["type"] as? String == "place" else { throw SpecError(description: "unknown op") }
            after.place(try specId(op["id"]), at: now, calendar: calendar)
            try assertChanged(c, before: before, after: after)
            let expect = try c.value("expect") as? [String: Any] ?? [:]
            XCTAssertEqual(after.order(at: now, calendar: calendar).map(\.id), try specIds(expect["order"]), c.label)
        }
    }
}
