import XCTest
import PinTodoCore

final class TodoTests: XCTestCase {
    /// One-off, remind at 09:00 and due at 18:00 on 2026-12-09.
    private var todo = Todo(title: "t", remindAt: at("2026-12-09 09:00"), dueAt: at("2026-12-09 18:00"))

    func testIsDoneFollowsCompletedAt() {
        XCTAssertFalse(Todo(title: "a").isDone)
        XCTAssertTrue(Todo(title: "a", completedAt: at("2026-12-09 10:00")).isDone)
    }

    func testStatusNormalBeforeTimes() {
        XCTAssertEqual(todo.status(at: at("2026-12-09 08:59"), calendar: cal), .normal)
    }

    func testStatusRemindingFromRemindTime() {
        XCTAssertEqual(todo.status(at: at("2026-12-09 09:00"), calendar: cal), .reminding)
    }

    func testStatusOverdueWinsOverReminding() {
        XCTAssertEqual(todo.status(at: at("2026-12-09 18:00"), calendar: cal), .overdue)
    }

    func testStatusDoneWinsOverOverdue() {
        todo.completedAt = at("2026-12-09 17:00")
        XCTAssertEqual(todo.status(at: at("2026-12-09 19:00"), calendar: cal), .done)
    }

    func testDailyUsesTodaysTimeOfDay() {
        let daily = Todo(title: "d", isDaily: true, dueAt: at("2026-12-01 18:00"))
        XCTAssertEqual(daily.status(at: at("2026-12-09 17:59"), calendar: cal), .normal)
        XCTAssertEqual(daily.status(at: at("2026-12-09 18:00"), calendar: cal), .overdue)
    }

    func testOccurrenceDropsSeconds() {
        let late = Todo(title: "s", dueAt: at("2026-12-09 18:00:37"))
        XCTAssertEqual(late.status(at: at("2026-12-09 18:00"), calendar: cal), .overdue)
    }

    func testSetDailyOffRebasesTimesToToday() {
        var daily = Todo(title: "d", isDaily: true,
                         remindAt: at("2026-12-01 09:00"), dueAt: at("2026-12-01 18:00"))
        daily.setDaily(false, at: at("2026-12-09 10:00"), calendar: cal)
        XCTAssertFalse(daily.isDaily)
        XCTAssertEqual(daily.remindAt, at("2026-12-09 09:00"))
        XCTAssertEqual(daily.dueAt, at("2026-12-09 18:00"))
    }

    func testSetDailyOnKeepsStoredTimes() {
        todo.setDaily(true, at: at("2026-12-20 10:00"), calendar: cal)
        XCTAssertTrue(todo.isDaily)
        XCTAssertEqual(todo.remindAt, at("2026-12-09 09:00"))
        XCTAssertEqual(todo.dueAt, at("2026-12-09 18:00"))
    }
}
