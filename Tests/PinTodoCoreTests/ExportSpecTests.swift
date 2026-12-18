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

final class TmpDiag: XCTestCase {
    func testDiag() throws {
        let c = try specCases("export.json")[0]
        let s = c["csv"] as! String
        XCTFail("DIAG first scalars: \(s.unicodeScalars.prefix(3).map { String($0.value, radix: 16) }) utf8: \(s.utf8.prefix(6).map { $0 })")
    }
}
