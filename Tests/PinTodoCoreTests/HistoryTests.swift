import XCTest
import PinTodoCore

final class HistoryTests: XCTestCase {
    private let a = UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!
    private let b = UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!
    private let c = UUID(uuidString: "00000000-0000-4000-8000-00000000000C")!
    /// A todo this Mac does not have.
    private let unknown = UUID(uuidString: "00000000-0000-4000-8000-00000000000D")!
    private let now = at("2026-12-23 21:00")
    private let created = at("2026-12-20 09:00")

    /// A finished result; its day is the day of `completed`.
    private func row(_ id: UUID, _ title: String, _ completed: String) -> DayResult {
        return DayResult(todoId: id, day: String(completed.prefix(10)), title: title, isDaily: true,
                         urgency: 2, importance: 2, remindAt: nil, dueAt: nil, completedAt: at(completed))
    }

    private func page(_ board: Board) -> HistoryPage {
        return HistoryList().page(of: board, HistoryQuery(range: .all), filter: "", limit: 1000, at: now, calendar: cal)
    }

    /// "# title" for a group's title, "title time" for a completion.
    private func outline(_ page: HistoryPage) -> [String] {
        page.lines.map { line in
            switch line {
            case .title(let text): return "# " + text
            case .row(let row): return row.completion.title + " " + row.time
            }
        }
    }

    /// Two days of this year and one of the last.
    private var threeDays: Board {
        Board(results: [row(b, "买咖啡豆", "2026-12-23 09:12"), row(c, "搬家", "2025-12-30 08:00"),
                        row(a, "运动", "2026-12-22 20:30"), row(a, "运动", "2026-12-23 20:41")])
    }

    // MARK: Limit

    func testLimitCountsCompletionsOnly() {
        let whole = outline(page(threeDays))
        let list = HistoryList()
        for (limit, lines) in [(2, 3), (3, 5)] {
            let found = list.page(of: threeDays, HistoryQuery(range: .all), filter: "", limit: limit, at: now, calendar: cal)
            XCTAssertEqual(outline(found), Array(whole.prefix(lines)), "limit \(limit)")
            XCTAssertEqual(found.total, 4, "limit \(limit)")
        }
    }

    // MARK: One list, asked again and again

    func testFollowsTheBoardTheQueryAndTheDay() throws {
        var tokyo = cal
        tokyo.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        var board = Board(todos: [Todo(id: a, title: "运动", isDaily: true, createdAt: created),
                                  Todo(id: b, title: "买咖啡豆", createdAt: created)])
        board.tick(a, at: at("2026-12-23 20:00"), calendar: cal)
        let list = HistoryList()
        func ask(_ query: HistoryQuery, at now: Date, _ calendar: Calendar = cal, filter: String = "") -> [String] {
            outline(list.page(of: board, query, filter: filter, limit: 1000, at: now, calendar: calendar))
        }
        let today = HistoryQuery(range: .today)
        XCTAssertEqual(ask(today, at: now), ["# 12月23日 周三", "运动 20:00"])
        board.tick(b, at: at("2026-12-23 20:30"), calendar: cal)
        XCTAssertEqual(ask(today, at: now), ["# 12月23日 周三", "买咖啡豆 20:30", "运动 20:00"])
        XCTAssertEqual(ask(today, at: now, tokyo), ["# 12月23日 周三", "买咖啡豆 21:30", "运动 21:00"])
        XCTAssertEqual(ask(HistoryQuery(range: .today, sort: .title), at: now), ["买咖啡豆 20:30", "运动 20:00"])
        XCTAssertEqual(ask(today, at: at("2026-12-24 08:00")), [])

        // The range without a first day stays the same at midnight; what the lines say does not.
        let everything = HistoryQuery(range: .all, sort: .title)
        XCTAssertEqual(ask(everything, at: now), ["买咖啡豆 20:30", "运动 20:00"])
        XCTAssertEqual(ask(everything, at: at("2026-12-24 08:00")), ["买咖啡豆 12-23 20:30", "运动 12-23 20:00"])

        // From here on each question differs from the one before it in a single thing.
        XCTAssertEqual(ask(today, at: now), ["# 12月23日 周三", "买咖啡豆 20:30", "运动 20:00"])
        XCTAssertEqual(ask(HistoryQuery(range: .today, reversed: true), at: now),
                       ["# 12月23日 周三", "运动 20:00", "买咖啡豆 20:30"])
        XCTAssertEqual(ask(today, at: now), ["# 12月23日 周三", "买咖啡豆 20:30", "运动 20:00"])
        XCTAssertEqual(ask(today, at: now, filter: "咖啡"), ["# 12月23日 周三", "买咖啡豆 20:30"])
        XCTAssertEqual(ask(today, at: now), ["# 12月23日 周三", "买咖啡豆 20:30", "运动 20:00"])
        let results = board.results
        board.delete(b, at: now, calendar: cal)
        XCTAssertEqual(board.results, results, "only the todos changed")
        XCTAssertEqual(ask(today, at: now), ["# 12月23日 周三", "运动 20:00"])
        board.results.append(row(unknown, "搬家", "2026-12-23 08:00"))
        XCTAssertEqual(ask(today, at: now), ["# 12月23日 周三", "运动 20:00", "搬家 08:00"])
    }

    // MARK: What a line says

    /// The page tells its lines apart by these.
    func testLineIds() {
        XCTAssertEqual(page(threeDays).lines.prefix(2).map(\.id),
                       ["t-12月23日 周三", "r-00000000-0000-4000-8000-00000000000A-2026-12-23"])
    }

    func testLabels() {
        XCTAssertEqual(HistoryRange.allCases.map(\.label), ["今天", "3 天", "7 天", "30 天", "全部"])
        XCTAssertEqual(HistorySort.allCases.map(\.label), ["完成时间", "记录时间", "重要程度", "紧急程度", "标题"])
    }

    // MARK: Speed

    /// Keeps out a scan of the todos or a new formatter for every row. CI runs a debug build: the times printed
    /// are for reference.
    func testThousandsOfCompletionsStayQuick() throws {
        let dailies = (0..<10).map { Todo(title: "每天第 \($0) 件", isDaily: true, createdAt: created) }
        var board = Board(todos: dailies)
        for back in 0..<500 {
            let completed = try XCTUnwrap(cal.date(byAdding: .day, value: -back, to: at("2026-12-23 20:00")))
            let day = Stamp.day(completed, cal)
            for daily in dailies {
                board.results.append(DayResult(todoId: daily.id, day: day, title: daily.title, isDaily: true, urgency: 2,
                                               importance: 2, remindAt: nil, dueAt: nil, completedAt: completed))
            }
        }
        let words = ["买咖啡豆", "回复邮件", "提交报销单", "Call mum", "写周报", "预约牙医", "Book flight", "整理照片"]
        for number in 0..<2000 {
            let completed = at("2026-12-01 08:00").addingTimeInterval(TimeInterval(number * 60))
            let todo = Todo(title: "\(words[number % words.count]) \(number)", completedAt: completed, createdAt: created)
            board.todos.append(todo)
            board.results.append(DayResult(todoId: todo.id, day: Stamp.day(completed, cal), title: todo.title,
                                           isDaily: false, urgency: 2, importance: 2, remindAt: nil, dueAt: nil,
                                           completedAt: completed))
        }

        let list = HistoryList()
        func ask(_ filter: String) -> HistoryPage {
            list.page(of: board, HistoryQuery(range: .all, sort: .title), filter: filter, limit: 200, at: now, calendar: cal)
        }
        let clock = ContinuousClock()
        var first: HistoryPage?
        let opening = clock.measure { first = ask("") }
        XCTAssertEqual(first?.total, 7000)
        XCTAssertEqual(first?.lines.count, 200)
        var totals: [Int] = []
        let typing = clock.measure { totals = (100..<120).map { ask("\($0)").total } }
        XCTAssertFalse(totals.contains(0))
        print("7000 completions by title: first page \(opening), 20 filters \(typing)")
        XCTAssertLessThan(opening, .seconds(3))
        XCTAssertLessThan(typing, .seconds(3))
    }
}
