import XCTest
import PinTodoCore

final class DisplaySpecTests: XCTestCase {
    private func name(_ status: TodoStatus) -> String {
        switch status {
        case .normal: return "normal"
        case .reminding: return "reminding"
        case .overdue: return "overdue"
        case .done: return "done"
        }
    }

    func testDisplay() {
        runCases("display.json") { c in
            let now = try specTime(c.value("now")), calendar = try specCalendar(c.value("zone"))
            let board = Board(todos: try specTodos(c.json["todos"]))
            let expect = try c.value("expect") as? [String: Any] ?? [:]
            XCTAssertEqual(board.undone(at: now, calendar: calendar).map(\.id), try specIds(expect["undone"]), c.label)
            XCTAssertEqual(board.done(at: now, calendar: calendar).map(\.id), try specIds(expect["done"]), c.label)
            var actual: [UUID: String] = [:]
            for todo in board.order(at: now, calendar: calendar) { actual[todo.id] = name(todo.status(at: now, calendar: calendar)) }
            var expected: [UUID: String] = [:]
            for (id, status) in expect["status"] as? [String: String] ?? [:] {
                let key = try specId(id)
                expected[key] = status
            }
            XCTAssertEqual(actual, expected, c.label)
        }
    }

    func testAlerts() {
        runCases("alerts.json") { c in
            let now = try specTime(c.value("now")), calendar = try specCalendar(c.value("zone"))
            let board = Board(todos: try specTodos(c.json["todos"]))
            let expect = try c.value("expect") as? [String: Any] ?? [:]
            XCTAssertEqual(board.alerts(after: try specTime(c.value("lastCheck")), upTo: now, calendar: calendar),
                           try specIds(expect["alerts"]), c.label)
        }
    }
}
