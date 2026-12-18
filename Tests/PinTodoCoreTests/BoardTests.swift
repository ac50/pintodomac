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

    /// An editor open on a daily todo first set on an earlier day: 提醒时间 moved from 09:00 to 11:00, then
    /// 每天必做 unticked. The touched time lands on today at 11:00, the same as unticking first; the untouched
    /// deadline follows the record.
    func testUntickingDailyMovesATouchedTimeOntoToday() {
        var board = Board(todos: [Todo(id: a, title: "A", isDaily: true, remindAt: at("2026-12-01 09:00"),
                                       dueAt: at("2026-12-01 18:00"), createdAt: at("2026-12-01 08:00"))])
        let before = board.todo(a)!
        let opened = EditorValues(before)
        var left = opened
        left.remindAt = at("2026-12-01 11:00:37")
        let switchedAt = at("2026-12-12 08:30")
        board.setDaily(a, false, at: switchedAt, calendar: cal)
        let shown = EditorValues.followingDailySwitch(opened: opened, left: left, before: before,
                                                      after: board.todo(a)!, at: switchedAt, calendar: cal)
        XCTAssertEqual(shown.opened.remindAt, at("2026-12-01 09:00"))
        XCTAssertEqual(shown.left.remindAt, at("2026-12-12 11:00"))
        XCTAssertEqual(shown.opened.dueAt, at("2026-12-12 18:00"))
        XCTAssertEqual(shown.left.dueAt, at("2026-12-12 18:00"))

        let closedAt = at("2026-12-12 08:31")
        board.finishEditing(a, opened: shown.opened, left: shown.left, dailyToggled: true, at: closedAt, calendar: cal)
        XCTAssertEqual(board.todo(a)?.isDaily, false)
        XCTAssertEqual(board.todo(a)?.remindAt, at("2026-12-12 11:00"))
        XCTAssertEqual(board.todo(a)?.dueAt, at("2026-12-12 18:00"))
        XCTAssertEqual(board.todo(a)?.status(at: closedAt, calendar: cal), TodoStatus.normal)
        XCTAssertEqual(board.alerts(after: closedAt, upTo: at("2026-12-12 11:00"), calendar: cal), [a])
    }

    func testUntickingDailyKeepsATimeTurnedOff() {
        var board = Board(todos: [Todo(id: a, title: "A", isDaily: true, remindAt: at("2026-12-01 09:00"),
                                       createdAt: at("2026-12-01 08:00"))])
        let before = board.todo(a)!
        let opened = EditorValues(before)
        var left = opened
        left.remindAt = nil
        board.setDaily(a, false, at: now, calendar: cal)
        let shown = EditorValues.followingDailySwitch(opened: opened, left: left, before: before,
                                                      after: board.todo(a)!, at: now, calendar: cal)
        XCTAssertEqual(shown.opened.remindAt, at("2026-12-01 09:00"))
        XCTAssertNil(shown.left.remindAt)
    }

    /// One-off → daily leaves the times as they are (5.5), touched or not.
    func testTickingDailyLeavesATouchedTimeAsSet() {
        var board = Board(todos: [Todo(id: a, title: "A", remindAt: at("2026-12-14 09:00"),
                                       createdAt: at("2026-12-10 09:00"))])
        let before = board.todo(a)!
        let opened = EditorValues(before)
        var left = opened
        left.remindAt = at("2026-12-14 10:00")
        board.setDaily(a, true, at: now, calendar: cal)
        let shown = EditorValues.followingDailySwitch(opened: opened, left: left, before: before,
                                                      after: board.todo(a)!, at: now, calendar: cal)
        XCTAssertEqual(shown.opened.remindAt, at("2026-12-14 09:00"))
        XCTAssertEqual(shown.left.remindAt, at("2026-12-14 10:00"))
        XCTAssertNil(shown.opened.dueAt)
        XCTAssertNil(shown.left.dueAt)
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

    // MARK: Alerts

    private func alerts(_ todo: Todo, after last: String, upTo now: String) -> Bool {
        return !Board(todos: [todo]).alerts(after: at(last), upTo: at(now), calendar: cal).isEmpty
    }

    func testAlertsWindowIsExclusiveAtLastInclusiveAtNow() {
        let todo = Todo(title: "r", remindAt: at("2026-12-09 09:00"))
        XCTAssertFalse(alerts(todo, after: "2026-12-09 08:58", upTo: "2026-12-09 08:59"))
        XCTAssertTrue(alerts(todo, after: "2026-12-09 08:59", upTo: "2026-12-09 09:00"))
        XCTAssertFalse(alerts(todo, after: "2026-12-09 09:00", upTo: "2026-12-09 09:01"))
    }

    func testAlertsOnDueTime() {
        let todo = Todo(title: "d", dueAt: at("2026-12-09 18:00"))
        XCTAssertTrue(alerts(todo, after: "2026-12-09 17:59", upTo: "2026-12-09 18:00"))
    }

    func testAlertsSkipDone() {
        let todo = Todo(title: "d", dueAt: at("2026-12-09 18:00"), completedAt: at("2026-12-09 12:00"))
        XCTAssertFalse(alerts(todo, after: "2026-12-09 17:59", upTo: "2026-12-09 18:00"))
    }

    func testAlertsDailyUseDayOfNow() {
        let todo = Todo(title: "r", isDaily: true, remindAt: at("2026-12-01 09:00"))
        XCTAssertTrue(alerts(todo, after: "2026-12-09 08:59", upTo: "2026-12-09 09:00"))
    }

    // MARK: Attention

    private func attention(_ todos: [Todo]) -> TodoStatus {
        return Board(todos: todos).attention(at: at("2026-12-09 10:00"), calendar: cal)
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

    // MARK: Sync

    private func row(_ id: UUID, _ day: String, pending: Set<ResultField> = [.completedAt],
                     rejected: Bool = false) -> DayResult {
        return DayResult(todoId: id, day: day, title: "R", isDaily: true, urgency: 2, importance: 2,
                         remindAt: nil, dueAt: nil, completedAt: nil, pending: pending, rejected: rejected)
    }

    func testOutgoingStopsAtTheLimitAndSkipsRejected() {
        let refused = Todo(title: "refused", pending: [.title], rejected: true)
        let board = Board(todos: [refused] + (0..<250).map { _ in Todo(title: "t", pending: [.title]) })
        let batch = board.outgoing()
        XCTAssertEqual(batch.todos.count, 200)
        XCTAssertFalse(batch.todos.contains { $0.id == refused.id })
        XCTAssertEqual(batch.sent.count, 200)
    }

    func testOutgoingKeepsATodoWithItsResults() {
        let t1 = Todo(id: a, title: "T1", pending: [.title])
        let t2 = Todo(id: b, title: "T2", pending: [.title])
        let board = Board(todos: [t1, t2], results: [row(b, "2026-12-10"), row(b, "2026-12-11"),
                                                     row(a, "2026-12-10"), row(a, "2026-12-11")])
        let batch = board.outgoing(limit: 3)
        XCTAssertEqual(batch.todos, [t1])
        XCTAssertEqual(batch.results, [row(a, "2026-12-10"), row(a, "2026-12-11")])
    }

    func testOutgoingRemembersTheStampsSent() {
        var stamps = TodoField.zeroStamps
        stamps[.title] = 7
        let todo = Todo(title: "t", stamps: stamps, pending: [.title])
        let sent: [String: Int64] = ["title": 7, "isDaily": 0, "remindAt": 0, "dueAt": 0, "completedAt": 0,
                                     "urgency": 0, "importance": 0, "position": 0, "deletedAt": 0]
        XCTAssertEqual(Board(todos: [todo]).outgoing().sent, [SentRecord(key: todo.key, stamps: sent)])
    }

    func testRestartMarksEverythingPending() {
        var board = Board(todos: [Todo(id: a, title: "A")], results: [row(a, "2026-12-11", pending: [], rejected: true)],
                          state: DeviceState(epoch: "e1", lastSeq: 12))
        XCTAssertEqual(board.rejectedCount, 1)
        board.restart(epoch: nil)
        XCTAssertEqual(board.todo(a)?.pending, Set(TodoField.allCases))
        XCTAssertEqual(board.results.first?.pending, Set(ResultField.allCases))
        XCTAssertEqual(board.results.first?.rejected, false)
        XCTAssertEqual(board.state.lastSeq, 0)
        XCTAssertNil(board.state.epoch)
        XCTAssertEqual(board.rejectedCount, 0)
    }

    /// The server came back from an older backup: its title is older than the one here, and the one here
    /// was already uploaded. Restarting first keeps the newer value and sends it again.
    func testRestartKeepsTheNewerLocalValue() throws {
        let created = at("2026-12-10 09:00")
        var newer = TodoField.zeroStamps
        newer[.title] = 2000
        var older = TodoField.zeroStamps
        older[.title] = 1000
        let backup = Todo(id: a, title: "旧", createdAt: created, stamps: older)
        let other = Todo(id: b, title: "N", createdAt: created)
        var board = Board(todos: [Todo(id: a, title: "新", createdAt: created, stamps: newer)],
                          state: DeviceState(epoch: "e1", lastSeq: 12))
        let response = try SyncResponse(wire: [
            "epoch": "e2", "seq": 3, "more": false, "clock": 0,
            "todos": [backup.wire(local: false), other.wire(local: false)],
            "results": [Any](), "rejected": [Any](),
        ] as [String: Any])

        let outcome = board.apply(response, sent: [], since: 12)
        XCTAssertTrue(outcome.restart)
        XCTAssertTrue(outcome.syncAgain)
        XCTAssertEqual(board.todo(a)?.title, "新")
        XCTAssertEqual(board.todo(a)?.stamps[.title], 2000)
        XCTAssertEqual(board.todo(a)?.pending, Set(TodoField.allCases))
        XCTAssertEqual(board.todo(b), other)
        XCTAssertEqual(board.todo(b)?.pending, [])
        XCTAssertEqual(board.state.lastSeq, 0)
        XCTAssertEqual(board.state.epoch, "e2")
    }
}
