import XCTest
import PinTodoCore

final class ToggleSpecTests: XCTestCase {
    func testToggle() {
        runCases("toggle.json") { c in
            let now = try specTime(c.value("now")), calendar = try specCalendar(c.value("zone"))
            let before = try specBoard(c)
            var after = before
            let op = try c.value("op") as? [String: Any] ?? [:]
            let id = try specId(op["id"])
            switch op["type"] as? String {
            case "tick": after.tick(id, at: now, calendar: calendar)
            case "untick": after.untick(id, at: now, calendar: calendar)
            case let type: throw SpecError(description: "unknown op \(type ?? "nil")")
            }
            try assertChanged(c, before: before, after: after)
        }
    }
}
