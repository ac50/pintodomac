import XCTest
import PinTodoCore

final class BoardTests: XCTestCase {
    private let now = at("2026-12-12 10:00")
    private let a = UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!
    private let b = UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!
    private let c = UUID(uuidString: "00000000-0000-4000-8000-00000000000C")!

    private func board() -> Board {
        let created = at("2026-12-10 09:00")
        return Board(todos: [
            Todo(id: a, title: "A", createdAt: created, position: "F"),
            Todo(id: b, title: "B", createdAt: created, position: "V"),
            Todo(id: c, title: "C", createdAt: created, position: "k"),
        ])
    }

    private func order(_ board: Board) -> [UUID] {
        return board.undone(at: now, calendar: cal).map(\.id)
    }

    func testNextStampIsNowOrOneAboveTheClock() {
        var board = Board(state: DeviceState(clock: 1797036005000))
        XCTAssertEqual(board.nextStamp(at: Date(timeIntervalSince1970: 1797036000)), 1797036005001)
        XCTAssertEqual(board.nextStamp(at: Date(timeIntervalSince1970: 1797036010.5)), 1797036010500)
        XCTAssertEqual(board.state.clock, 1797036010500)
    }

    func testMoveUndoneToTheEnd() {
        var board = board()
        board.moveUndone(a, to: 3, at: now, calendar: cal)
        XCTAssertEqual(order(board), [b, c, a])
        let moved = board.todo(a)
        XCTAssertEqual(moved?.position, "s")
        XCTAssertEqual(moved?.stamps[.position], Int64(now.timeIntervalSince1970 * 1000))
        XCTAssertEqual(moved?.pending, [.position])
    }

    func testMoveUndoneToTheTop() {
        var board = board()
        board.moveUndone(c, to: 0, at: now, calendar: cal)
        XCTAssertEqual(order(board), [c, a, b])
        XCTAssertEqual(board.todo(c)?.position, "7")
    }

    func testMoveUndoneDown() {
        var board = board()
        board.moveUndone(a, to: 2, at: now, calendar: cal)
        XCTAssertEqual(order(board), [b, a, c])
        XCTAssertEqual(board.todo(a)?.position, "c")
    }

    func testMoveUndoneOntoItsOwnSlotChangesNothing() {
        let before = board()
        var board = before
        board.moveUndone(a, to: 0, at: now, calendar: cal)
        board.moveUndone(a, to: 1, at: now, calendar: cal)
        XCTAssertEqual(board, before)
    }
}
