import XCTest
import PinTodoCore

final class ExportSpecTests: XCTestCase {
    func testExport() {
        runCases("export.json") { c in
            let now = try specTime(c.value("now")), calendar = try specCalendar(c.value("zone"))
            let board = Board(todos: try specTodos(c.json["todos"]), results: try specResults(c.json["results"]))
            let csv = board.historyCSV(at: now, calendar: calendar)
            // JSONSerialization drops the byte-order mark that opens "csv" (CI showed it), so the mark is
            // checked on its own and the rest is compared with the expected text.
            let bom = "\u{FEFF}"
            XCTAssertTrue(csv.hasPrefix(bom), c.label)
            XCTAssertEqual(String(csv.dropFirst(bom.count)), try (c.value("csv") as? String)?.replacingOccurrences(of: bom, with: ""), c.label)
        }
    }
}
