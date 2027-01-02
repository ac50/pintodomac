import XCTest
import PinTodoCore

final class CompletionsTests: XCTestCase {
    private let a = UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!
    private let b = UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!
    private let created = at("2026-12-20 09:00")

    private func row(_ id: UUID, _ day: String, _ completed: String?, isDaily: Bool = true) -> DayResult {
        return DayResult(todoId: id, day: day, title: "运动", isDaily: isDaily, urgency: 2, importance: 2,
                         remindAt: nil, dueAt: nil, completedAt: completed.map { at($0) })
    }

    private func line(_ board: Board, _ id: UUID, _ day: String) throws -> Completion {
        return try XCTUnwrap(board.completions(calendar: cal).first { $0.todoId == id && $0.day == day })
    }

    // MARK: Taking one back

    func testUntickTakesTodaysCompletionBack() throws {
        var board = Board(todos: [Todo(id: a, title: "运动", isDaily: true, createdAt: created)])
        board.tick(a, at: at("2026-12-23 20:41"), calendar: cal)
        let now = at("2026-12-23 21:00")
        let today = try line(board, a, "2026-12-23")
        XCTAssertTrue(board.canUntick(today, at: now, calendar: cal))
        board.untick(today, at: now, calendar: cal)
        XCTAssertNotNil(board.todo(a))
        XCTAssertNil(board.todo(a)?.completedAt)
        XCTAssertFalse(board.completions(calendar: cal).contains { $0.day == "2026-12-23" })
        XCTAssertEqual(board.undone(at: now, calendar: cal).map(\.id), [a])
    }

    /// The circle was still drawn as today's when it was clicked: the click neither ticks the new day nor takes
    /// back a part of yesterday's completion.
    func testUntickJustAfterMidnightChangesNothing() throws {
        let now = at("2026-12-23 00:00:02")
        for todo in [Todo(id: b, title: "买咖啡豆", createdAt: created),
                     Todo(id: a, title: "运动", isDaily: true, createdAt: created)] {
            var board = Board(todos: [todo])
            board.tick(todo.id, at: at("2026-12-22 23:58"), calendar: cal)
            let yesterday = try line(board, todo.id, "2026-12-22")
            XCTAssertFalse(board.canUntick(yesterday, at: now, calendar: cal), todo.title)
            let before = board
            board.untick(yesterday, at: now, calendar: cal)
            XCTAssertEqual(board, before, todo.title)
        }
    }

    /// The line was drawn before the todo was deleted or was gone from this Mac: completions.json cannot list it.
    func testOnlyWhatIsDoneTodayCanBeUnticked() throws {
        let now = at("2026-12-23 21:00")
        let result = row(a, "2026-12-23", "2026-12-23 20:00")
        let done = Todo(id: a, title: "运动", isDaily: true, completedAt: at("2026-12-23 20:00"), createdAt: created)
        let today = try line(Board(todos: [done], results: [result]), a, "2026-12-23")

        var deleted = done
        deleted.deletedAt = at("2026-12-23 20:30")
        XCTAssertFalse(Board(todos: [deleted], results: [result]).canUntick(today, at: now, calendar: cal))
        XCTAssertFalse(Board(results: [result]).canUntick(today, at: now, calendar: cal))
    }

    func testTickedTwiceTodayCanBeUnticked() throws {
        let now = at("2026-12-23 21:00")
        var board = Board(todos: [Todo(id: a, title: "运动", isDaily: true, completedAt: at("2026-12-23 09:00"),
                                       createdAt: created)],
                          results: [row(a, "2026-12-23", "2026-12-23 10:00")])
        let today = try line(board, a, "2026-12-23")
        XCTAssertTrue(board.canUntick(today, at: now, calendar: cal))
        board.untick(today, at: now, calendar: cal)
        XCTAssertNil(board.todo(a)?.completedAt)
        XCTAssertEqual(board.results.map(\.key), [RecordKey(todoId: a, day: "2026-12-23")])
        XCTAssertNil(board.results.first?.completedAt)
    }

    // MARK: Both pages together

    func testEveryTodoIsOnAPage() {
        let now = at("2026-12-23 10:00")
        let never = Todo(title: "每天，从没做过", isDaily: true, createdAt: created)
        let yesterday = Todo(title: "每天，昨天做过", isDaily: true, completedAt: at("2026-12-22 20:00"),
                             createdAt: created)
        let today = Todo(title: "每天，今天做过", isDaily: true, completedAt: at("2026-12-23 08:00"),
                         createdAt: created)
        let unfinished = Todo(title: "一次，未完成", createdAt: created)
        let old = Todo(title: "一次，早就完成", completedAt: at("2026-12-01 12:00"), createdAt: at("2026-11-30 09:00"))
        let fresh = Todo(title: "一次，今天完成", completedAt: at("2026-12-23 09:00"), createdAt: created)
        let todos = [never, yesterday, today, unfinished, old, fresh]
        let board = Board(todos: todos, results: [
            row(yesterday.id, "2026-12-22", "2026-12-22 20:00"),
            row(fresh.id, "2026-12-23", "2026-12-23 09:00", isDaily: false),
        ])
        let undone = Set(board.undone(at: now, calendar: cal).map(\.id))
        let completions = board.completions(calendar: cal)
        XCTAssertEqual(undone.union(completions.map(\.todoId)), Set(todos.map(\.id)))
        let doneToday = Set(completions.filter { $0.day == "2026-12-23" }.map(\.todoId))
        XCTAssertEqual(doneToday, [today.id, fresh.id])
        XCTAssertTrue(undone.isDisjoint(with: doneToday))
    }
}
