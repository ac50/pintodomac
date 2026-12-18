import Foundation

/// The CSV conventions of history.csv (internal).
enum CSV {
    static let header = "日期,事项,类型,紧急程度,重要程度,最晚完成,完成时间"

    /// Quoted when it holds a comma, a quote or a line break; quotes doubled.
    static func field(_ text: String) -> String {
        guard text.rangeOfCharacter(from: CharacterSet(charactersIn: ",\"\n\r")) != nil else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}

extension Board {
    /// The whole history.csv (5.12): a byte-order mark, the header, one line per exported row, each ending in "\n".
    public func historyCSV(at now: Date, calendar: Calendar) -> String {
        let today = Stamp.day(now, calendar)
        let deletedOn = Dictionary(todos.compactMap { todo in
            todo.deletedAt.map { (todo.id, Stamp.day($0, calendar)) }
        }, uniquingKeysWith: { first, _ in first })
        let rows = results.filter { row in
            if row.completedAt != nil { return true }
            // Unfinished: only a daily's row counts, and not for a day still running or after its todo was deleted.
            if !row.isDaily || row.day >= today { return false }
            if let deleted = deletedOn[row.todoId], row.day >= deleted { return false }
            return true
        }.sorted { a, b in
            if a.day != b.day { return a.day < b.day }
            if a.completedAt != b.completedAt {
                guard let x = a.completedAt else { return false }
                guard let y = b.completedAt else { return true }
                return x < y
            }
            if a.title != b.title { return Array(a.title.utf8).lexicographicallyPrecedes(Array(b.title.utf8)) }
            return Position.idLess(a.todoId, b.todoId)
        }
        let levels = [1: "低", 2: "中", 3: "高"]
        let lines = rows.map { row -> String in
            let due = row.dueAt.map { Stamp.string($0, row.isDaily ? "HH:mm" : "yyyy-MM-dd HH:mm", calendar) }
            let completed = row.completedAt.map { Stamp.string($0, "yyyy-MM-dd HH:mm", calendar) }
            return [row.day, row.title, row.isDaily ? "每天" : "一次", levels[row.urgency] ?? "", levels[row.importance] ?? "",
                    due ?? "", completed ?? ""].map(CSV.field).joined(separator: ",") + "\n"
        }
        return "\u{FEFF}" + CSV.header + "\n" + lines.joined()
    }
}
