import XCTest
import PinTodoCore

final class TodoTests: XCTestCase {
    /// One-off, remind at 09:00 and due at 18:00 on 2026-12-09.
    private var todo = Todo(title: "t", remindAt: at("2026-12-09 09:00"), dueAt: at("2026-12-09 18:00"))

    func testIsDoneOfADailyFollowsToday() {
        let completed = at("2026-12-08 20:00")
        let daily = Todo(title: "d", isDaily: true, completedAt: completed)
        XCTAssertTrue(daily.isDone(at: at("2026-12-08 21:00"), calendar: cal))
        XCTAssertFalse(daily.isDone(at: at("2026-12-09 10:00"), calendar: cal))
        let once = Todo(title: "o", completedAt: completed)
        XCTAssertTrue(once.isDone(at: at("2026-12-09 10:00"), calendar: cal))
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
}
