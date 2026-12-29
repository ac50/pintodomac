import Foundation

/// Date text shared by the data files, the wire format and the panel.
public enum Stamp {
    public static func string(_ date: Date, _ format: String, _ calendar: Calendar) -> String {
        formatter(format, calendar).string(from: date)
    }

    /// The formatter string(_:_:_:) uses, for callers that format many dates in one go. (internal)
    static func formatter(_ format: String, _ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter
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
