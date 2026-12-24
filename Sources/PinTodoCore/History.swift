import Foundation

/// Calendar days counted back from today, today included; 0 is everything (design 5.4).
public enum HistoryRange: Int, CaseIterable {
    case today = 1, days3 = 3, days7 = 7, days30 = 30, all = 0

    public var label: String {
        switch self {
        case .today: return "今天"
        case .days3, .days7, .days30: return "\(rawValue) 天"
        case .all: return "全部"
        }
    }
}

/// What the lines are sorted and grouped by (design 5.5).
public enum HistorySort: String, CaseIterable {
    case completed, created, importance, urgency, title

    public var label: String {
        switch self {
        case .completed: return "完成时间"
        case .created: return "记录时间"
        case .importance: return "重要程度"
        case .urgency: return "紧急程度"
        case .title: return "标题"
        }
    }
}

/// What the two menus of the 已完成 page say.
public struct HistoryQuery: Hashable {
    public var range: HistoryRange
    public var sort: HistorySort
    public var reversed: Bool

    public init(range: HistoryRange = .days7, sort: HistorySort = .completed, reversed: Bool = false) {
        self.range = range
        self.sort = sort
        self.reversed = reversed
    }

    /// What the page says when there is nothing to list (5.6); `filtering` is whether the filter holds text.
    public func emptyText(filtering: Bool) -> String {
        if filtering { return range == .all ? "没有找到。" : "这个范围里没有。" }
        switch range {
        case .today: return "今天还没有完成的事项"
        case .days3, .days7, .days30: return "最近 \(range.label)没有完成的事项"
        case .all: return "还没有完成过事项"
        }
    }
}

/// A completion with everything its line shows, so that drawing it asks for nothing else.
public struct HistoryRow: Equatable {
    public let completion: Completion
    /// The time at the end of the line (5.7).
    public let time: String
    /// The tooltip (5.7), one fact per line.
    public let details: String
    /// Whether the circle can be clicked (Board.canUntick).
    public let live: Bool
}

/// One line of the 已完成 page: a group's title, or a completion.
public enum HistoryLine: Identifiable, Equatable {
    case title(String)
    case row(HistoryRow)

    /// "t-<title>" or "r-<todo id>-<day>".
    public var id: String {
        switch self {
        case .title(let text): return "t-" + text
        case .row(let row): return "r-\(row.completion.todoId.uuidString)-\(row.completion.day)"
        }
    }
}

public struct HistoryPage: Equatable {
    public let lines: [HistoryLine]
    /// How many completions match, shown or not.
    public let total: Int
}

/// The lines of the 已完成 page. Keeps the sorted completions and the last answer, so a redraw or a letter
/// typed into the filter does not derive and sort everything again.
public final class HistoryList {
    /// What the sorted entries were made from. The zone goes by its identifier: two autoupdating time zones are
    /// always equal, whatever the system's zone has become.
    private struct Source: Equatable {
        let firstDay: String?
        let sort: HistorySort
        let reversed: Bool
        let timeZone: String
        let todos: [Todo]
        let results: [DayResult]
    }

    /// What the last answer was made from, besides the entries.
    private struct Request: Equatable {
        let needle: String
        let limit: Int
        let today: String
    }

    private var source: Source?
    private var entries: [HistoryEntry] = []
    /// nil when the entries are newer than the answer.
    private var request: Request?
    private var answer = HistoryPage(lines: [], total: 0)

    public init() {}

    /// The first `limit` completions that match, under their group titles.
    public func page(of board: Board, _ query: HistoryQuery, filter: String, limit: Int,
                     at now: Date, calendar: Calendar) -> HistoryPage {
        let today = Stamp.day(now, calendar)
        let firstDay = query.range == .all
            ? nil : WireTime.day(today, plus: 1 - query.range.rawValue, calendar: calendar)
        let source = Source(firstDay: firstDay, sort: query.sort, reversed: query.reversed,
                            timeZone: calendar.timeZone.identifier, todos: board.todos, results: board.results)
        if source != self.source {
            entries = HistoryEntry.sorted(board.completions(calendar: calendar).filter { completion in
                firstDay.map { completion.day >= $0 } ?? true
            }, by: query.sort, reversed: query.reversed)
            self.source = source
            request = nil
        }

        let request = Request(needle: Self.needle(filter), limit: limit, today: today)
        if request != self.request {
            let found = request.needle.isEmpty
                ? entries : entries.filter { $0.title.range(of: request.needle) != nil }
            let text = HistoryText(sort: query.sort, today: today, calendar: calendar)
            answer = HistoryPage(lines: Self.lines(found.prefix(limit), text) { completion in
                // canUntick makes a formatter each time, so only today's lines ask.
                completion.day == today && board.canUntick(completion, at: now, calendar: calendar)
            }, total: found.count)
            self.request = request
        }
        return answer
    }

    /// The entries as lines, with a title where a new group starts.
    private static func lines(_ entries: ArraySlice<HistoryEntry>, _ text: HistoryText,
                              isLive: (Completion) -> Bool) -> [HistoryLine] {
        var lines: [HistoryLine] = []
        var group: String?
        for entry in entries {
            let completion = entry.completion
            let title = text.group(of: completion)
            if let title, title != group { lines.append(.title(title)) }
            group = title
            lines.append(.row(HistoryRow(completion: completion, time: text.time(of: completion),
                                         details: text.details(of: completion), live: isLive(completion))))
        }
        return lines
    }
}

extension HistoryList {
    /// Whether the filter field holds anything to look for (blanks do not count).
    public static func isFiltering(_ filter: String) -> Bool {
        return !needle(filter).isEmpty
    }

    /// What the filter looks for in the comparable titles; empty when it looks for nothing.
    private static func needle(_ filter: String) -> String {
        return HistoryEntry.comparable(filter.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// A completion and its comparable title.
private struct HistoryEntry {
    let completion: Completion
    let title: String

    /// Upper and lower case, full and half width are the same (5.5, 5.6). Sorting and filtering both compare this.
    /// Folded before sorting, because the system's Chinese order contradicts itself on full-width digits; contiguous
    /// last, because it can also differ with the way a string is stored.
    static func comparable(_ title: String) -> String {
        // The width folding leaves the full-width space alone.
        var folded = title.replacingOccurrences(of: "\u{3000}", with: " ")
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
        folded.makeContiguousUTF8()
        return folded
    }

    /// 5.5: what is sorted by, then the later completion, then the id, then the later day; `reversed` turns the
    /// whole list around.
    static func sorted(_ completions: [Completion], by sort: HistorySort, reversed: Bool) -> [HistoryEntry] {
        let entries = completions.map { HistoryEntry(completion: $0, title: comparable($0.title)) }
        let ranks = sort == .title ? titleRanks(entries.map(\.title)) : [:]
        let ordered = entries.map { (entry: $0, rank: ranks[$0.title] ?? 0) }.sorted { x, y in
            let (a, b) = (x.entry.completion, y.entry.completion)
            switch sort {
            case .completed:
                if a.day != b.day { return a.day > b.day }
            case .created:
                if a.createdAt != b.createdAt {
                    // An unknown time goes last.
                    guard let later = a.createdAt else { return false }
                    guard let earlier = b.createdAt else { return true }
                    return later > earlier
                }
            case .importance:
                if a.importance != b.importance { return a.importance > b.importance }
            case .urgency:
                if a.urgency != b.urgency { return a.urgency > b.urgency }
            case .title:
                if x.rank != y.rank { return x.rank < y.rank }
            }
            if a.completedAt != b.completedAt { return a.completedAt > b.completedAt }
            if a.todoId != b.todoId { return Position.idLess(a.todoId, b.todoId) }
            return a.day > b.day
        }.map { $0.entry }
        return reversed ? ordered.reversed() : ordered
    }

    /// Simplified Chinese whatever the system's language is: Chinese by pinyin, numbers by size (5.5).
    private static let locale = Locale(identifier: "zh_Hans")

    private static func compare(_ a: String, _ b: String) -> ComparisonResult {
        return a.compare(b, options: [.numeric], range: nil, locale: locale)
    }

    /// The place of each distinct title, the same for titles that compare equal. By bytes first: a set has another
    /// order at every launch, and the system's order need not settle every pair.
    private static func titleRanks(_ titles: [String]) -> [String: Int] {
        let ordered = Set(titles).sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
            .sorted { compare($0, $1) == .orderedAscending }
        var ranks: [String: Int] = [:]
        var rank = 0
        var previous: String?
        for title in ordered {
            if let previous, compare(previous, title) != .orderedSame { rank += 1 }
            ranks[title] = rank
            previous = title
        }
        return ranks
    }
}

/// The words on the page's lines; one formatter serves them all.
private struct HistoryText {
    private static let weekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    private static let levels = [1: "低", 2: "中", 3: "高"]

    private let sort: HistorySort
    private let today: String
    /// "2026-"
    private let thisYear: String
    private let calendar: Calendar
    private let minutes: DateFormatter

    init(sort: HistorySort, today: String, calendar: Calendar) {
        self.sort = sort
        self.today = today
        self.calendar = calendar
        thisYear = String(today.prefix(5))
        minutes = Stamp.formatter("yyyy-MM-dd HH:mm", calendar)
    }

    /// The title of the group a completion is in (5.5); nil when the lines have no groups.
    func group(of completion: Completion) -> String? {
        switch sort {
        case .completed:
            return dayTitle(completion.day)
        case .created:
            guard let createdAt = completion.createdAt else { return "记录时间未知" }
            return "记录于 " + dayTitle(String(minutes.string(from: createdAt).prefix(10)))
        case .importance:
            return "重要：" + level(completion.importance)
        case .urgency:
            return "紧急：" + level(completion.urgency)
        case .title:
            return nil
        }
    }

    /// 5.7: the clock alone under a title that names the day; otherwise as much of the date as today leaves open.
    func time(of completion: Completion) -> String {
        let text = minutes.string(from: completion.completedAt)
        if sort == .completed || text.hasPrefix(today) { return String(text.suffix(5)) }
        return text.hasPrefix(thisYear) ? String(text.dropFirst(thisYear.count)) : text
    }

    /// The tooltip (5.7).
    func details(of completion: Completion) -> String {
        var facts = ["完成 " + minutes.string(from: completion.completedAt)]
        if let createdAt = completion.createdAt { facts.append("记录 " + minutes.string(from: createdAt)) }
        facts.append("重要 \(level(completion.importance)) · 紧急 \(level(completion.urgency))")
        return facts.joined(separator: "\n")
    }

    /// "12月23日 周三", with the year in front when it is not this one.
    private func dayTitle(_ day: String) -> String {
        guard let noon = Stamp.noon(ofDay: day, calendar) else { return day }
        let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: noon)
        guard let year = parts.year, let month = parts.month, let number = parts.day, let weekday = parts.weekday else {
            return day
        }
        return (day.hasPrefix(thisYear) ? "" : "\(year)年") + "\(month)月\(number)日 \(Self.weekdays[weekday - 1])"
    }

    private func level(_ value: Int) -> String {
        return Self.levels[value] ?? ""
    }
}
