import XCTest
import PinTodoCore

final class DayCloseSpecTests: XCTestCase {
    func testDayClose() {
        runCases("dayclose.json") { c in
            let now = try specTime(c.value("now")), calendar = try specCalendar(c.value("zone"))
            var before = try specBoard(c)
            let op = try c.value("op") as? [String: Any] ?? [:]
            guard op["type"] as? String == "closeDays" else { throw SpecError(description: "unknown op") }
            before.state.lastClosedDay = op["lastClosedDay"] as? String
            var after = before
            after.closeDays(at: now, calendar: calendar)
            try assertChanged(c, before: before, after: after)
            let expect = try c.value("expect") as? [String: Any] ?? [:]
            XCTAssertEqual(after.state.lastClosedDay, expect["lastClosedDay"] as? String, c.label)
        }
    }
}
