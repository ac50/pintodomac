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

    private func levels(_ importance: Int, title: String = "") -> EditorValues {
        return EditorValues(title: title, remindAt: nil, dueAt: nil, urgency: 2, importance: importance)
    }

    func testFinishEditingPlacesWhenImportanceRises() {
        var board = board()
        board.finishEditing(c, opened: levels(2), left: levels(3), dailyToggled: false, at: now, calendar: cal)
        XCTAssertEqual(board.todo(c)?.importance, 3)
        XCTAssertEqual(order(board), [c, a, b])
        XCTAssertEqual(board.todo(c)?.position, "7")
        XCTAssertEqual(board.todo(c)?.pending, [.importance, .position])
    }

    func testFinishEditingWithoutARankChangeLeavesThePosition() {
        var board = board()
        board.finishEditing(b, opened: levels(2, title: "B"), left: levels(2, title: "B2"), dailyToggled: false,
                            at: now, calendar: cal)
        XCTAssertEqual(board.todo(b)?.title, "B2")
        XCTAssertEqual(board.todo(b)?.position, "V")
    }

    func testFinishEditingAfterSwitchingDailyPlaces() {
        var board = board()
        if let index = board.todos.firstIndex(where: { $0.id == c }) { board.todos[index].importance = 3 }
        XCTAssertEqual(board.todo(c)?.position, "k")
        board.finishEditing(c, opened: levels(3), left: levels(3), dailyToggled: true, at: now, calendar: cal)
        XCTAssertEqual(order(board), [c, a, b])
    }

    func testFinishEditingOnADeletedTodoKeepsItDeleted() {
        var board = board()
        let deleted = at("2026-12-11 09:00")
        if let index = board.todos.firstIndex(where: { $0.id == b }) { board.todos[index].deletedAt = deleted }
        board.finishEditing(b, opened: levels(2), left: levels(3), dailyToggled: false, at: now, calendar: cal)
        XCTAssertEqual(board.todo(b)?.importance, 3)
        XCTAssertEqual(board.todo(b)?.deletedAt, deleted)
        XCTAssertEqual(board.todo(b)?.position, "V")
        XCTAssertFalse(board.order(at: now, calendar: cal).contains { $0.id == b })
    }

    func testToggleTicksADailyDoneYesterday() {
        var board = Board(todos: [Todo(id: a, title: "A", isDaily: true, completedAt: at("2026-12-11 20:00"),
                                       createdAt: at("2026-12-10 09:00"))])
        let tickedAt = at("2026-12-12 09:00:30")
        board.toggle(a, at: tickedAt, calendar: cal)
        XCTAssertEqual(board.todo(a)?.completedAt, tickedAt)
        XCTAssertEqual(board.results.first { $0.todoId == a && $0.day == "2026-12-12" }?.completedAt, tickedAt)
    }

    func testCloseDaysReportsWhetherAnythingChanged() {
        var board = Board()
        let moment = at("2026-12-12 09:00")
        XCTAssertTrue(board.closeDays(at: moment, calendar: cal))
        XCTAssertEqual(board.state.lastClosedDay, "2026-12-11")
        XCTAssertFalse(board.closeDays(at: moment, calendar: cal))
    }
}
