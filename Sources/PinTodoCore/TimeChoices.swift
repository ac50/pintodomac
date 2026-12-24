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

    /// The page of the day calendar: the date it shows and has selected.
    ///
    /// The Mac's graphical date picker has no month of its own to show. Its arrows move its date to the same day
    /// of the next or previous month (to that month's last day when it is shorter). Such a change only turns the
    /// page; any other change is a day the user picked.
    public struct CalendarPage: Equatable {
        public private(set) var shown: Date

        public init(showing date: Date) {
            shown = date
        }

        /// Takes the picker's new date: returns it when it is a picked day, nil when the page only turned.
        /// The page shows `date` afterwards either way.
        public mutating func select(_ date: Date, calendar: Calendar) -> Date? {
            let turned = Self.isTurn(from: shown, to: date, calendar: calendar)
            shown = date
            return turned ? nil : date
        }

        private static func isTurn(from old: Date, to new: Date, calendar: Calendar) -> Bool {
            guard !calendar.isDate(new, equalTo: old, toGranularity: .month),
                  let length = calendar.range(of: .day, in: .month, for: new)?.count else { return false }
            return calendar.component(.day, from: new) == min(calendar.component(.day, from: old), length)
        }
    }
}
