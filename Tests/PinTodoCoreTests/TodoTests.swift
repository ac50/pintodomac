import XCTest
import PinTodoCore

final class TodoTests: XCTestCase {
    func testIsDoneFollowsCompletedAt() {
        XCTAssertFalse(Todo(title: "a").isDone)
        XCTAssertTrue(Todo(title: "a", completedAt: at("2026-12-09 10:00")).isDone)
    }
}
