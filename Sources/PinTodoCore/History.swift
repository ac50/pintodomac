import Foundation

/// Date text shared by the state file, the history file and the panel.
public enum Stamp {
    public static func string(_ date: Date, _ format: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    public static func day(_ date: Date, _ calendar: Calendar) -> String {
        string(date, "yyyy-MM-dd", calendar)
    }

    /// Noon of a "yyyy-MM-dd" day, or nil if the text is not one. Noon, because
    /// midnight does not exist on days when the clocks move forward at midnight.
    static func noon(ofDay day: String, _ calendar: Calendar) -> Date? {
        let fields = day.split(separator: "-", omittingEmptySubsequences: false)
        let numbers = fields.compactMap { Int($0) }
        guard fields.count == 3, numbers.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2], hour: 12))
    }
}

/// The rows of `history.csv`: what became of a todo on one day.
public enum History {
    public static let header = "日期,事项,类型,最晚完成,完成时间"

    /// An empty last field means the todo was not completed that day.
    static func line(for todo: Todo, day: String, calendar: Calendar) -> String {
        let due = todo.dueAt.map { Stamp.string($0, todo.isDaily ? "HH:mm" : "yyyy-MM-dd HH:mm", calendar) }
        let completed = todo.completedAt.map { Stamp.string($0, "yyyy-MM-dd HH:mm", calendar) }
        return [day, todo.title, todo.isDaily ? "每天" : "一次", due ?? "", completed ?? ""]
            .map(escaped)
            .joined(separator: ",")
    }

    private static func escaped(_ field: String) -> String {
        guard field.rangeOfCharacter(from: CharacterSet(charactersIn: ",\"\n\r")) != nil else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
