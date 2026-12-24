import XCTest
import PinTodoCore

final class CompletionsTests: XCTestCase {
    private let a = UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!
    private let b = UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!
    private let c = UUID(uuidString: "00000000-0000-4000-8000-00000000000C")!
    private let created = at("2026-12-20 09:00")

    private func row(_ id: UUID, _ day: String, _ completed: String?, title: String = "运动",
                     isDaily: Bool = true) -> DayResult {
        return DayResult(todoId: id, day: day, title: title, isDaily: isDaily, urgency: 2, importance: 2,
                         remindAt: nil, dueAt: nil, completedAt: completed.map { at($0) })
    }

    /// The completions in a fixed order: completions(calendar:) promises none.
    private func lines(_ board: Board, _ calendar: Calendar = cal) -> [Completion] {
        return board.completions(calendar: calendar).sorted { x, y in
            if x.day != y.day { return x.day < y.day }
            return x.todoId.uuidString < y.todoId.uuidString
        }
    }

    private func line(_ board: Board, _ id: UUID, _ day: String) throws -> Completion {
        return try XCTUnwrap(lines(board).first { $0.todoId == id && $0.day == day })
    }

    // MARK: What is listed

    func testResultsAreListedAsTheyWereWhenDone() {
        let board = Board(todos: [Todo(id: a, title: "跑步", isDaily: true, completedAt: at("2026-12-22 21:00"),
                                       createdAt: created, importance: 3)],
                          results: [row(a, "2026-12-20", "2026-12-20 20:30"), row(a, "2026-12-21", nil),
                                    row(a, "2026-12-22", "2026-12-22 21:00")])
        XCTAssertEqual(lines(board), [
            Completion(todoId: a, day: "2026-12-20", title: "运动", isDaily: true, urgency: 2, importance: 2,
                       completedAt: at("2026-12-20 20:30"), createdAt: created),
            Completion(todoId: a, day: "2026-12-22", title: "运动", isDaily: true, urgency: 2, importance: 2,
                       completedAt: at("2026-12-22 21:00"), createdAt: created),
        ])
    }

    func testACompletionWithoutAResultComesFromTheTodo() {
        let todo = Todo(id: b, title: "买咖啡豆", completedAt: at("2026-12-22 09:12"), createdAt: created,
                        urgency: 3, importance: 1)
        let expected = [Completion(todoId: b, day: "2026-12-22", title: "买咖啡豆", isDaily: false, urgency: 3,
                                   importance: 1, completedAt: at("2026-12-22 09:12"), createdAt: created)]
        XCTAssertEqual(lines(Board(todos: [todo])), expected)
        let unfinished = row(b, "2026-12-22", nil, title: "咖啡", isDaily: false)
        XCTAssertEqual(lines(Board(todos: [todo], results: [unfinished])), expected)
    }

    func testACompletionIsListedOnce() throws {
        let sameDay = Board(todos: [Todo(id: a, title: "运动", isDaily: true, completedAt: at("2026-12-22 21:00"),
                                         createdAt: created)],
                            results: [row(a, "2026-12-22", "2026-12-22 20:00")])
        XCTAssertEqual(lines(sameDay).map(\.completedAt), [at("2026-12-22 20:00")])

        // One hour ahead of the calendar the row was written with, the same moment is on the next day.
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let sameMoment = Board(todos: [Todo(id: a, title: "运动", isDaily: true, completedAt: at("2026-12-22 23:50"),
                                            createdAt: created)],
                               results: [row(a, "2026-12-22", "2026-12-22 23:50")])
        XCTAssertEqual(lines(sameMoment, tokyo).map(\.day), ["2026-12-22"])
    }

    func testDeletionHidesThatDayAndLaterOnes() {
        let deleted = at("2026-12-22 08:00")
        let board = Board(todos: [
            Todo(id: a, title: "A", isDaily: true, completedAt: at("2026-12-22 07:30"), createdAt: created,
                 deletedAt: deleted),
            Todo(id: b, title: "B", completedAt: at("2026-12-22 07:00"), createdAt: created, deletedAt: deleted),
            Todo(id: c, title: "C", completedAt: at("2026-12-21 07:00"), createdAt: created, deletedAt: deleted),
        ], results: [row(a, "2026-12-20", "2026-12-20 20:30"), row(a, "2026-12-21", "2026-12-21 20:30"),
                     row(a, "2026-12-22", "2026-12-22 07:30")])
        XCTAssertEqual(lines(board).map(\.id), [
            RecordKey(todoId: a, day: "2026-12-20"),
            RecordKey(todoId: a, day: "2026-12-21"),
            RecordKey(todoId: c, day: "2026-12-21"),
        ])
    }

    func testAResultOfAnUnknownTodoIsListed() {
        let board = Board(results: [row(a, "2026-12-22", "2026-12-22 20:00")])
        XCTAssertEqual(lines(board), [
            Completion(todoId: a, day: "2026-12-22", title: "运动", isDaily: true, urgency: 2, importance: 2,
                       completedAt: at("2026-12-22 20:00"), createdAt: nil),
        ])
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
        XCTAssertFalse(lines(board).contains { $0.day == "2026-12-23" })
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

    func testOnlyWhatIsDoneTodayCanBeUnticked() throws {
        let now = at("2026-12-23 21:00")
        let result = row(a, "2026-12-23", "2026-12-23 20:00")
        let done = Todo(id: a, title: "运动", isDaily: true, completedAt: at("2026-12-23 20:00"), createdAt: created)
        let today = try line(Board(todos: [done], results: [result]), a, "2026-12-23")

        var deleted = done
        deleted.deletedAt = at("2026-12-23 20:30")
        var undone = done
        undone.completedAt = nil
        XCTAssertFalse(Board(todos: [deleted], results: [result]).canUntick(today, at: now, calendar: cal))
        XCTAssertFalse(Board(todos: [undone], results: [result]).canUntick(today, at: now, calendar: cal))
        XCTAssertFalse(Board(results: [result]).canUntick(today, at: now, calendar: cal))

        // Done on both days: only the day of the line decides.
        let both = Board(todos: [done], results: [row(a, "2026-12-22", "2026-12-22 20:00"), result])
        XCTAssertTrue(both.canUntick(today, at: now, calendar: cal))
        XCTAssertFalse(both.canUntick(try line(both, a, "2026-12-22"), at: now, calendar: cal))
        // Today's line, but the todo was last done yesterday: only its completedAt decides.
        var yesterday = done
        yesterday.completedAt = at("2026-12-22 20:00")
        XCTAssertFalse(Board(todos: [yesterday], results: [result]).canUntick(today, at: now, calendar: cal))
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

    // MARK: Adding with levels

    func testAddKeepsTheLevelsAskedFor() {
        let now = at("2026-12-23 10:00")
        let before = Board(todos: [Todo(id: a, title: "A", createdAt: created, position: "F"),
                                   Todo(id: b, title: "B", createdAt: created, position: "V")])
        var board = before
        board.add(c, title: " 买咖啡豆 ", urgency: 3, importance: 1, at: now, calendar: cal)
        let added = board.todo(c)
        XCTAssertEqual(added?.title, "买咖啡豆")
        XCTAssertEqual(added?.urgency, 3)
        XCTAssertEqual(added?.importance, 1)
        XCTAssertEqual(added?.isDaily, false)
        XCTAssertNotNil(added)
        XCTAssertNil(added?.remindAt)
        XCTAssertNil(added?.dueAt)
        XCTAssertEqual(board.undone(at: now, calendar: cal).map(\.id), [a, b, c])

        var plain = before
        plain.add(c, title: "买咖啡豆", at: now, calendar: cal)
        XCTAssertEqual(plain.todo(c)?.urgency, 2)
        XCTAssertEqual(plain.todo(c)?.importance, 2)
    }
}
