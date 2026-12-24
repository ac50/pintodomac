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

    /// A finished result; its day is the day of `completed` unless given.
    private func row(_ id: UUID, _ title: String, _ completed: String, day: String? = nil,
                     urgency: Int = 2, importance: Int = 2) -> DayResult {
        return DayResult(todoId: id, day: day ?? String(completed.prefix(10)), title: title, isDaily: true,
                         urgency: urgency, importance: importance, remindAt: nil, dueAt: nil,
                         completedAt: at(completed))
    }

    private func page(_ board: Board, _ sort: HistorySort = .completed, range: HistoryRange = .all,
                      reversed: Bool = false, filter: String = "", limit: Int = 1000) -> HistoryPage {
        return HistoryList().page(of: board, HistoryQuery(range: range, sort: sort, reversed: reversed),
                                  filter: filter, limit: limit, at: now, calendar: cal)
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

    private func rows(_ page: HistoryPage) -> [HistoryRow] {
        page.lines.compactMap { line in
            if case .row(let row) = line { return row }
            return nil
        }
    }

    private func titles(_ page: HistoryPage) -> [String] {
        rows(page).map(\.completion.title)
    }

    /// Two days of this year and one of the last.
    private var threeDays: Board {
        Board(results: [row(b, "买咖啡豆", "2026-12-23 09:12"), row(c, "搬家", "2025-12-30 08:00"),
                        row(a, "运动", "2026-12-22 20:30"), row(a, "运动", "2026-12-23 20:41")])
    }

    // MARK: Ranges

    func testRangesCountCalendarDays() {
        let days = ["2025-12-30", "2026-11-23", "2026-11-24", "2026-12-16", "2026-12-17", "2026-12-20", "2026-12-21",
                    "2026-12-23", "2026-12-25"]
        let board = Board(todos: [Todo(id: a, title: "运动", isDaily: true, createdAt: at("2025-12-01 09:00"))],
                          results: days.map { row(a, "运动", $0 + " 20:00") })
        let newestFirst = Array(days.reversed())
        for (range, count) in [(HistoryRange.today, 2), (.days3, 3), (.days7, 5), (.days30, 7), (.all, 9)] {
            let found = page(board, range: range)
            XCTAssertEqual(rows(found).map(\.completion.day), Array(newestFirst.prefix(count)), "\(range)")
            XCTAssertEqual(found.total, count, "\(range)")
        }
    }

    // MARK: Order and groups

    func testByCompletionTime() {
        XCTAssertEqual(outline(page(threeDays)), [
            "# 12月23日 周三", "运动 20:41", "买咖啡豆 09:12", "# 12月22日 周二", "运动 20:30",
            "# 2025年12月30日 周二", "搬家 08:00",
        ])
        XCTAssertEqual(outline(page(threeDays, reversed: true)), [
            "# 2025年12月30日 周二", "搬家 08:00", "# 12月22日 周二", "运动 20:30",
            "# 12月23日 周三", "买咖啡豆 09:12", "运动 20:41",
        ])
    }

    func testByCreationTime() {
        let board = Board(todos: [Todo(id: a, title: "运动", isDaily: true, createdAt: created),
                                  Todo(id: b, title: "买咖啡豆", createdAt: at("2026-12-22 10:00"))],
                          results: [row(unknown, "搬家", "2026-12-19 08:00"), row(a, "运动", "2026-12-21 20:00"),
                                    row(b, "买咖啡豆", "2026-12-22 11:00"), row(a, "运动", "2026-12-22 20:30")])
        XCTAssertEqual(outline(page(board, .created)), [
            "# 记录于 12月22日 周二", "买咖啡豆 12-22 11:00",
            "# 记录于 12月20日 周日", "运动 12-22 20:30", "运动 12-21 20:00",
            "# 记录时间未知", "搬家 12-19 08:00",
        ])
        XCTAssertEqual(outline(page(board, .created, reversed: true)), [
            "# 记录时间未知", "搬家 12-19 08:00",
            "# 记录于 12月20日 周日", "运动 12-21 20:00", "运动 12-22 20:30",
            "# 记录于 12月22日 周二", "买咖啡豆 12-22 11:00",
        ])
    }

    func testByLevels() {
        let board = Board(results: [row(a, "甲", "2026-12-23 10:00", urgency: 1, importance: 3),
                                    row(b, "乙", "2026-12-23 11:00", urgency: 2, importance: 1),
                                    row(c, "丙", "2026-12-23 12:00", urgency: 3, importance: 3)])
        XCTAssertEqual(outline(page(board, .importance)),
                       ["# 重要：高", "丙 12:00", "甲 10:00", "# 重要：低", "乙 11:00"])
        XCTAssertEqual(outline(page(board, .urgency)),
                       ["# 紧急：高", "丙 12:00", "# 紧急：中", "乙 11:00", "# 紧急：低", "甲 10:00"])
    }

    /// Which of emoji, digits, Chinese and English comes first is the system's rule (design 5.5); the order inside
    /// each of them is ours to keep.
    func testByTitle() {
        let shuffled = ["运动", "Buy milk", "第１００章", "10 月报告", "🎉 年会", "买咖啡豆", "zoom 会议", "第１９章",
                        "阿姨生日", "3 月报告", "PPT 初稿"]
        let board = Board(results: shuffled.map { row(UUID(), $0, "2026-12-23 07:00") }
            + [row(UUID(), "buy milk", "2026-12-23 08:00"), row(UUID(), "Buy Milk", "2026-12-23 09:00")])
        let found = page(board, .title)
        XCTAssertEqual(titles(found), ["🎉 年会", "3 月报告", "10 月报告", "阿姨生日", "第１９章", "第１００章", "买咖啡豆",
                                       "运动", "Buy Milk", "buy milk", "Buy milk", "PPT 初稿", "zoom 会议"])
        XCTAssertEqual(found.lines.count, 13, "no group titles")
    }

    func testTiesGoByCompletionTimeThenId() {
        let board = Board(results: [row(b, "b", "2026-12-23 10:00"), row(c, "c", "2026-12-23 10:01"),
                                    row(a, "a", "2026-12-23 10:00")])
        XCTAssertEqual(titles(page(board, .importance)), ["c", "a", "b"])
    }

    // MARK: Filter and limit

    func testFilterMatchesTitles() {
        let board = Board(results: [row(UUID(), "Buy Milk", "2026-12-23 12:00"),
                                    row(UUID(), "ＢＵＹ　ＴＥＡ", "2026-12-23 11:00"),
                                    row(UUID(), "买咖啡豆", "2026-12-23 10:00"), row(UUID(), "咖啡", "2026-12-23 09:00")])
        let all = ["Buy Milk", "ＢＵＹ　ＴＥＡ", "买咖啡豆", "咖啡"]
        let list = HistoryList()
        for (filter, expected) in [("buy", Array(all[0...1])), ("buy tea", [all[1]]), (" 咖啡 ", Array(all[2...3])),
                                   ("", all), ("  ", all), ("　", all), ("没有的", [])] {
            let found = list.page(of: board, HistoryQuery(range: .all), filter: filter, limit: 1000, at: now, calendar: cal)
            XCTAssertEqual(titles(found), expected, "\"\(filter)\"")
            XCTAssertEqual(found.total, expected.count, "\"\(filter)\"")
            XCTAssertEqual(HistoryList.isFiltering(filter), expected != all, "\"\(filter)\"")
        }
        XCTAssertEqual(page(board, filter: "没有的").lines, [])
    }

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
        func ask(_ query: HistoryQuery, at now: Date, _ calendar: Calendar = cal) -> [String] {
            outline(list.page(of: board, query, filter: "", limit: 1000, at: now, calendar: calendar))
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

    func testOnlyTodaysLineIsLive() {
        var board = Board(todos: [Todo(id: a, title: "运动", isDaily: true, createdAt: created)],
                          results: [row(a, "运动", "2026-12-22 20:30"), row(unknown, "搬家", "2026-12-23 08:00")])
        board.tick(a, at: at("2026-12-23 20:41"), calendar: cal)
        let found = rows(page(board))
        XCTAssertEqual(found.count, 3)
        XCTAssertEqual(found.filter(\.live).map(\.completion.id), [RecordKey(todoId: a, day: "2026-12-23")])
    }

    func testTimeAtTheEndOfALine() {
        let board = Board(results: [row(a, "运动", "2026-12-23 20:41"), row(a, "运动", "2026-12-22 20:41"),
                                    row(a, "运动", "2025-12-30 20:41")])
        XCTAssertEqual(rows(page(board)).map(\.time), ["20:41", "20:41", "20:41"])
        XCTAssertEqual(rows(page(board, .title)).map(\.time), ["20:41", "12-22 20:41", "2025-12-30 20:41"])
    }

    func testDetails() {
        let board = Board(todos: [Todo(id: a, title: "运动", isDaily: true, createdAt: created)],
                          results: [row(a, "运动", "2026-12-22 20:41", urgency: 2, importance: 3),
                                    row(unknown, "搬家", "2026-12-21 08:00", urgency: 1, importance: 2)])
        XCTAssertEqual(rows(page(board)).map(\.details), [
            "完成 2026-12-22 20:41\n记录 2026-12-20 09:00\n重要 高 · 紧急 中",
            "完成 2026-12-21 08:00\n重要 中 · 紧急 低",
        ])
    }

    func testEmptyTexts() {
        let texts = { (filtering: Bool) in
            HistoryRange.allCases.map { HistoryQuery(range: $0).emptyText(filtering: filtering) }
        }
        XCTAssertEqual(texts(false), ["今天还没有完成的事项", "最近 3 天没有完成的事项", "最近 7 天没有完成的事项",
                                      "最近 30 天没有完成的事项", "还没有完成过事项"])
        XCTAssertEqual(texts(true), ["这个范围里没有。", "这个范围里没有。", "这个范围里没有。", "这个范围里没有。", "没有找到。"])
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
