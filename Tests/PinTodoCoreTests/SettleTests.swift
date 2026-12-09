import XCTest
import PinTodoCore

final class SettleTests: XCTestCase {
    /// The design's example day, 2026-12-09: two dailies and two one-offs.
    private func sample() -> TodoList {
        TodoList(day: "2026-12-09", todos: [
            Todo(title: "运动", isDaily: true,
                 dueAt: at("2026-12-09 21:00"), completedAt: at("2026-12-09 20:41")),
            Todo(title: "喝够八杯水", isDaily: true),
            Todo(title: "回复王总邮件",
                 dueAt: at("2026-12-09 18:00"), completedAt: at("2026-12-09 17:20")),
            Todo(title: "提交报销单"),
        ])
    }

    private let exampleRows = [
        "2026-12-09,运动,每天,21:00,2026-12-09 20:41",
        "2026-12-09,喝够八杯水,每天,,",
        "2026-12-09,回复王总邮件,一次,2026-12-09 18:00,2026-12-09 17:20",
    ]

    func testSettleSameDayDoesNothing() {
        var list = sample()
        let before = list
        XCTAssertEqual(list.settle(at: at("2026-12-09 23:59"), calendar: cal), [])
        XCTAssertEqual(list, before)
    }

    func testSettleWritesExampleRows() {
        var list = sample()
        XCTAssertEqual(list.settle(at: at("2026-12-10 00:00"), calendar: cal), exampleRows)
    }

    func testSettleResetsDailiesAndDropsDoneOneOffs() {
        var list = sample()
        _ = list.settle(at: at("2026-12-10 00:00"), calendar: cal)
        XCTAssertEqual(list.day, "2026-12-10")
        XCTAssertEqual(list.todos.map(\.title), ["运动", "喝够八杯水", "提交报销单"])
        XCTAssertTrue(list.todos.allSatisfy { !$0.isDone })
    }

    func testSettleBackfillsSkippedDays() {
        var list = sample()
        let lines = list.settle(at: at("2026-12-12 08:00"), calendar: cal)
        XCTAssertEqual(lines, exampleRows + [
            "2026-12-10,运动,每天,21:00,",
            "2026-12-10,喝够八杯水,每天,,",
            "2026-12-11,运动,每天,21:00,",
            "2026-12-11,喝够八杯水,每天,,",
        ])
        XCTAssertEqual(list.day, "2026-12-12")
    }

    func testSettleDoesNothingWhenDayIsInFuture() {
        var list = sample()
        list.day = "2026-12-20"
        let before = list
        XCTAssertEqual(list.settle(at: at("2026-12-09 10:00"), calendar: cal), [])
        XCTAssertEqual(list, before)
    }

    func testSettleRepairsUnreadableDay() {
        var list = sample()
        list.day = "坏的"
        let todos = list.todos
        XCTAssertEqual(list.settle(at: at("2026-12-09 10:00"), calendar: cal), [])
        XCTAssertEqual(list.day, "2026-12-09")
        XCTAssertEqual(list.todos, todos)
    }

    func testSettleReadsDayWrittenWithoutPadding() {
        var list = sample()
        list.day = "2026-12-9"
        XCTAssertEqual(list.settle(at: at("2026-12-10 00:00"), calendar: cal), exampleRows)
        XCTAssertEqual(list.day, "2026-12-10")
    }

    func testLineEscapesSpecialCharacters() {
        var list = TodoList(day: "2026-12-09", todos: [Todo(title: "a,b \"c\"\nd", isDaily: true)])
        XCTAssertEqual(list.settle(at: at("2026-12-10 00:00"), calendar: cal),
                       ["2026-12-09,\"a,b \"\"c\"\"\nd\",每天,,"])
    }

    func testHeader() {
        XCTAssertEqual(History.header, "日期,事项,类型,最晚完成,完成时间")
    }
}
