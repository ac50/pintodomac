import XCTest
import PinTodoCore

/// The samples of the 已完成 page and of the time choices.
final class HistorySpecTests: XCTestCase {
    func testCompletions() {
        runCases("completions.json") { c in
            let now = try specTime(c.value("now")), calendar = try specCalendar(c.value("zone"))
            let board = Board(todos: try specTodos(c.json["todos"]), results: try specResults(c.json["results"]))
            let expect = try c.value("expect") as? [String: Any] ?? [:]
            guard let expected = expect["completions"] as? [[String: Any]] else {
                throw SpecError(description: "expect.completions is not an array of objects")
            }
            let actual = board.completions(calendar: calendar).map { completion -> [String: Any] in
                var createdAt: Any = NSNull()
                if let time = completion.createdAt { createdAt = WireTime.format(time) }
                return ["todoId": completion.todoId.uuidString, "day": completion.day, "title": completion.title,
                        "isDaily": completion.isDaily, "urgency": completion.urgency,
                        "importance": completion.importance, "completedAt": WireTime.format(completion.completedAt),
                        "createdAt": createdAt,
                        "canUntick": board.canUntick(completion, at: now, calendar: calendar)]
            }
            XCTAssertEqual(actual.count, expected.count, "\(c.label): number of completions")
            XCTAssertEqual(byTodoAndDay(actual) as NSArray, byTodoAndDay(expected) as NSArray, c.label)
        }
    }

    func testHistory() {
        runCases("history.json") { c in
            let now = try specTime(c.value("now")), calendar = try specCalendar(c.value("zone"))
            let board = Board(todos: try specTodos(c.json["todos"]), results: try specResults(c.json["results"]))
            let asked = try c.value("query") as? [String: Any] ?? [:]
            guard let reversed = asked["reversed"] as? Bool, let filter = asked["filter"] as? String else {
                throw SpecError(description: "query lacks reversed or filter")
            }
            let query = HistoryQuery(range: try range(asked["range"]), sort: try sort(asked["sort"]), reversed: reversed)
            let page = HistoryList().page(of: board, query, filter: filter, limit: 100_000, at: now, calendar: calendar)

            let expect = try c.value("expect") as? [String: Any] ?? [:]
            guard let expected = expect["lines"] as? [[String: Any]] else {
                throw SpecError(description: "expect.lines is not an array of objects")
            }
            XCTAssertEqual(page.lines.map(shape) as NSArray, expected as NSArray, c.label)
            XCTAssertEqual(page.total, expected.filter { $0["group"] == nil }.count, "\(c.label): total")
            if page.lines.isEmpty {
                XCTAssertEqual(query.emptyText(filtering: HistoryList.isFiltering(filter)),
                               expect["emptyText"] as? String, "\(c.label): empty text")
            } else {
                XCTAssertTrue(expect["emptyText"] is NSNull, "\(c.label): empty text with lines")
            }
        }
    }

    func testTimeChoices() {
        runCases("timechoices.json") { c in
            switch try c.value("kind") as? String {
            case "minutes":
                let current = try c.value("current")
                guard current is NSNull || current is Int else {
                    throw SpecError(description: "current is not a number or null: \(current)")
                }
                XCTAssertEqual(TimeChoices.minutes(including: current as? Int), try c.value("expect") as? [Int], c.label)
            case "default":
                let calendar = try specCalendar(c.value("zone"))
                XCTAssertEqual(TimeChoices.defaultTime(after: try specTime(c.value("now")), calendar: calendar),
                               try specTime(c.value("expect")), c.label)
            case "setHour":
                let time = try specTime(c.value("time")), calendar = try specCalendar(c.value("zone"))
                XCTAssertEqual(TimeChoices.setting(hour: try number(c, "hour"), of: time, calendar: calendar),
                               try specTime(c.value("expect")), c.label)
            case "setMinute":
                let time = try specTime(c.value("time")), calendar = try specCalendar(c.value("zone"))
                XCTAssertEqual(TimeChoices.setting(minute: try number(c, "minute"), of: time, calendar: calendar),
                               try specTime(c.value("expect")), c.label)
            case "setDay":
                let time = try specTime(c.value("time")), calendar = try specCalendar(c.value("zone"))
                XCTAssertEqual(TimeChoices.setting(day: try specTime(c.value("day")), of: time, calendar: calendar),
                               try specTime(c.value("expect")), c.label)
            case let kind: throw SpecError(description: "unknown kind \(kind ?? "nil")")
            }
        }
    }

    /// completions(calendar:) promises no order.
    private func byTodoAndDay(_ rows: [[String: Any]]) -> [[String: Any]] {
        func key(_ row: [String: Any]) -> String { "\(row["todoId"] ?? "") \(row["day"] ?? "")" }
        return rows.sorted { key($0) < key($1) }
    }

    /// A line of the page as history.json writes it.
    private func shape(_ line: HistoryLine) -> [String: Any] {
        switch line {
        case .title(let text):
            return ["group": text]
        case .row(let row):
            return ["todoId": row.completion.todoId.uuidString, "day": row.completion.day,
                    "title": row.completion.title, "time": row.time, "details": row.details, "live": row.live]
        }
    }

    private func range(_ value: Any?) throws -> HistoryRange {
        switch value as? String {
        case "today": return .today
        case "3": return .days3
        case "7": return .days7
        case "30": return .days30
        case "all": return .all
        default: throw SpecError(description: "unknown range \(String(describing: value))")
        }
    }

    private func sort(_ value: Any?) throws -> HistorySort {
        guard let text = value as? String, let sort = HistorySort(rawValue: text) else {
            throw SpecError(description: "unknown sort \(String(describing: value))")
        }
        return sort
    }

    private func number(_ c: SpecCase, _ key: String) throws -> Int {
        guard let number = try c.value(key) as? Int else { throw SpecError(description: "\(key) is not a number") }
        return number
    }
}
