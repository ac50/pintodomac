import Foundation

/// The values the settings popover offers for a time (design 1), and the moments they make.
/// Every moment returned has seconds 0.
public enum TimeChoices {
    /// 0...23.
    public static let hours: [Int] = Array(0...23)

    /// 0, 5, ..., 55; `current` is added, in order, when it is not on a 5-minute step.
    public static func minutes(including current: Int?) -> [Int] {
        var values = Array(stride(from: 0, through: 55, by: 5))
        if let current, !values.contains(current) {
            values.append(current)
            values.sort()
        }
        return values
    }

    /// One hour after `now`, moved up to the next 5-minute mark; a time already on a mark stays.
    public static func defaultTime(after now: Date, calendar: Calendar) -> Date {
        let later = calendar.date(byAdding: .hour, value: 1, to: now) ?? now
        let whole = minuteStart(of: later, calendar: calendar)
        let minute = calendar.component(.minute, from: whole)
        let step = (5 - minute % 5) % 5
        return calendar.date(byAdding: .minute, value: step, to: whole) ?? whole
    }

    /// `time` with its hour replaced (same local day and minute).
    public static func setting(hour: Int, of time: Date, calendar: Calendar) -> Date {
        var parts = calendar.dateComponents([.year, .month, .day, .minute], from: time)
        parts.hour = hour
        parts.second = 0
        return calendar.date(from: parts) ?? time
    }

    /// `time` with its minute replaced (same local day and hour).
    public static func setting(minute: Int, of time: Date, calendar: Calendar) -> Date {
        var parts = calendar.dateComponents([.year, .month, .day, .hour], from: time)
        parts.minute = minute
        parts.second = 0
        return calendar.date(from: parts) ?? time
    }

    /// `time` moved to the local day of `day`, keeping its hour and minute.
    public static func setting(day: Date, of time: Date, calendar: Calendar) -> Date {
        var parts = calendar.dateComponents([.year, .month, .day], from: day)
        let clock = calendar.dateComponents([.hour, .minute], from: time)
        parts.hour = clock.hour
        parts.minute = clock.minute
        parts.second = 0
        return calendar.date(from: parts) ?? time
    }

    private static func minuteStart(of date: Date, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return calendar.date(from: parts) ?? date
    }
}
