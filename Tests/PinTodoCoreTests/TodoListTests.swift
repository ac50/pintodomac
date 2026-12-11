import XCTest
import PinTodoCore

final class TodoListTests: XCTestCase {
    private let now = at("2026-12-09 10:00")

    /// [A, B✓, C, D] in the user's order.
    private func sample() -> TodoList {
        TodoList(day: "2026-12-09", todos: [
            Todo(title: "A"),
            Todo(title: "B", completedAt: at("2026-12-09 08:00")),
            Todo(title: "C"),
            Todo(title: "D"),
        ])
    }

    private func titles(_ todos: [Todo]) -> [String] { todos.map(\.title) }

    // MARK: Editing

    func testAddTrimsAndAppends() {
        var list = sample()
        list.add("  买菜 ")
        XCTAssertEqual(titles(list.todos), ["A", "B", "C", "D", "买菜"])
        XCTAssertEqual(list.todos.last, Todo(id: list.todos.last?.id ?? UUID(), title: "买菜"))
    }

    func testAddIgnoresBlank() {
        var list = TodoList(day: "2026-12-09")
        list.add("   ")
        XCTAssertTrue(list.todos.isEmpty)
    }

    func testToggleSetsAndClearsCompletedAt() {
        var list = sample()
        let id = list.todos[0].id
        list.toggle(id, at: now)
        XCTAssertEqual(list.todos[0].completedAt, now)
        list.toggle(id, at: now)
        XCTAssertNil(list.todos[0].completedAt)
    }

    func testRenameTrimsAndIgnoresBlank() {
        var list = sample()
        let id = list.todos[0].id
        list.rename(id, to: " 新 ")
        XCTAssertEqual(list.todos[0].title, "新")
        list.rename(id, to: "  ")
        XCTAssertEqual(list.todos[0].title, "新")
    }

    func testRemove() {
        var list = sample()
        list.remove(list.todos[2].id)
        XCTAssertEqual(titles(list.todos), ["A", "B", "D"])
    }

    func testUpdateReplacesById() {
        var list = sample()
        var changed = list.todos[2]
        changed.isDaily = true
        changed.dueAt = at("2026-12-09 18:00")
        list.update(changed)
        XCTAssertEqual(list.todos[2], changed)
        XCTAssertEqual(titles(list.todos), ["A", "B", "C", "D"])
    }

    // MARK: Order

    func testUndoneAndDoneKeepUserOrder() {
        var list = sample()
        list.todos[3].completedAt = now
        XCTAssertEqual(titles(list.undone), ["A", "C"])
        XCTAssertEqual(titles(list.done), ["B", "D"])
    }

    func testMoveUndoneKeepsDoneSlots() {
        var list = sample()
        list.moveUndone(from: IndexSet(integer: 2), to: 0)
        XCTAssertEqual(titles(list.todos), ["D", "B", "A", "C"])
    }

    func testMoveUndoneDownCountsDestinationBeforeRemoval() {
        var list = sample()
        list.moveUndone(from: IndexSet(integer: 0), to: 3)
        XCTAssertEqual(titles(list.todos), ["C", "B", "D", "A"])
    }

    func testMoveUndoneIgnoresOutOfRange() {
        var list = sample()
        list.moveUndone(from: IndexSet(integer: 9), to: 0)
        XCTAssertEqual(titles(list.todos), ["A", "B", "C", "D"])
    }

    // MARK: Alerts

    private func alerts(_ todo: Todo, after last: String, upTo now: String) -> Bool {
        TodoList(day: "2026-12-09", todos: [todo]).hasAlert(after: at(last), upTo: at(now), calendar: cal)
    }

    func testHasAlertWindowIsExclusiveAtLastInclusiveAtNow() {
        let todo = Todo(title: "r", remindAt: at("2026-12-09 09:00"))
        XCTAssertFalse(alerts(todo, after: "2026-12-09 08:58", upTo: "2026-12-09 08:59"))
        XCTAssertTrue(alerts(todo, after: "2026-12-09 08:59", upTo: "2026-12-09 09:00"))
        XCTAssertFalse(alerts(todo, after: "2026-12-09 09:00", upTo: "2026-12-09 09:01"))
    }

    func testHasAlertOnDueTime() {
        let todo = Todo(title: "d", dueAt: at("2026-12-09 18:00"))
        XCTAssertTrue(alerts(todo, after: "2026-12-09 17:59", upTo: "2026-12-09 18:00"))
    }

    func testHasAlertSkipsDone() {
        let todo = Todo(title: "d", dueAt: at("2026-12-09 18:00"), completedAt: at("2026-12-09 12:00"))
        XCTAssertFalse(alerts(todo, after: "2026-12-09 17:59", upTo: "2026-12-09 18:00"))
    }

    func testHasAlertDailyUsesDayOfNow() {
        let todo = Todo(title: "r", isDaily: true, remindAt: at("2026-12-01 09:00"))
        XCTAssertTrue(alerts(todo, after: "2026-12-09 08:59", upTo: "2026-12-09 09:00"))
    }

    // MARK: Attention

    private func attention(_ todos: [Todo]) -> TodoStatus {
        TodoList(day: "2026-12-09", todos: todos).attention(at: now, calendar: cal)
    }

    func testAttentionIsNormalWhenNothingIsDue() {
        XCTAssertEqual(attention([]), .normal)
        XCTAssertEqual(attention([Todo(title: "a"), Todo(title: "r", remindAt: at("2026-12-09 11:00"))]), .normal)
    }

    func testAttentionIsRemindingOnceAReminderHasPassed() {
        XCTAssertEqual(attention([Todo(title: "a"), Todo(title: "r", remindAt: at("2026-12-09 09:00"))]), .reminding)
    }

    func testAttentionOverdueWinsOverReminding() {
        XCTAssertEqual(attention([Todo(title: "r", remindAt: at("2026-12-09 09:00")),
                                  Todo(title: "d", dueAt: at("2026-12-09 09:30"))]), .overdue)
    }

    func testAttentionIgnoresDoneTodos() {
        XCTAssertEqual(attention([Todo(title: "d", dueAt: at("2026-12-09 09:30"),
                                       completedAt: at("2026-12-09 09:40"))]), .normal)
    }
}
