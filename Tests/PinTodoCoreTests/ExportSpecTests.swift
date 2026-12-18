import XCTest
import PinTodoCore

final class ExportSpecTests: XCTestCase {
    func testExport() {
        runCases("export.json") { c in
            let now = try specTime(c.value("now")), calendar = try specCalendar(c.value("zone"))
            let board = Board(todos: try specTodos(c.json["todos"]), results: try specResults(c.json["results"]))
            XCTAssertEqual(board.historyCSV(at: now, calendar: calendar), try c.value("csv") as? String, c.label)
        }
    }
}
