import Foundation

/// Times and days as they are written on the wire (design 5.4). Strict on purpose: the readers of the
/// system frameworks accept other ranges than the server and the Android client do.
public enum WireTime {
    private static let timePattern = try? NSRegularExpression(
        pattern: "^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(\\.[0-9]{1,9})?(Z|[+-][0-9]{2}:[0-9]{2})$")
    private static let dayPattern = try? NSRegularExpression(pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$")

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        return calendar
    }()

    /// A time by the reading rules of 5.4, floored to whole seconds; nil when not accepted.
    public static func parse(_ text: String) -> Date? {
        guard let groups = matchGroups(timePattern, text), groups.count == 9 else { return nil }
        let numbers = (1...6).compactMap { Int(groups[$0]) }
        guard numbers.count == 6 else { return nil }
        let (year, month, day, hour, minute, second) = (numbers[0], numbers[1], numbers[2], numbers[3], numbers[4], numbers[5])
        guard hour <= 23, minute <= 59, second <= 59,
              let midnight = date(year, month, day) else { return nil }
        var offset = 0
        let zone = groups[8]
        if zone != "Z" {
            guard let zoneHour = Int(zone.dropFirst().prefix(2)), let zoneMinute = Int(zone.suffix(2)),
                  zoneHour <= 23, zoneMinute <= 59 else { return nil }
            offset = (zoneHour * 3600 + zoneMinute * 60) * (zone.hasPrefix("-") ? -1 : 1)
        }
        return midnight.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60 + second - offset))
    }

    /// "2026-12-12T12:41:07Z": UTC, whole seconds, the fraction dropped.
    public static func format(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = utc
        formatter.timeZone = utc.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
        return formatter.string(from: second(date))
    }

    /// A zero-padded yyyy-MM-dd that exists on the calendar.
    public static func isDay(_ text: String) -> Bool {
        guard let groups = matchGroups(dayPattern, text) else { return false }
        let numbers = text.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3, groups.count == 1 else { return false }
        return date(numbers[0], numbers[1], numbers[2]) != nil
    }

    /// Local midnight at the start of `day`; nil when `day` is not a day.
    public static func start(ofDay day: String, calendar: Calendar) -> Date? {
        guard isDay(day), let noon = Stamp.noon(ofDay: day, calendar) else { return nil }
        return calendar.startOfDay(for: noon)
    }

    /// The day `days` after `day` (negative goes back); nil when `day` is not a day.
    public static func day(_ day: String, plus days: Int, calendar: Calendar) -> String? {
        guard isDay(day), let noon = Stamp.noon(ofDay: day, calendar),
              let moved = calendar.date(byAdding: .day, value: days, to: noon) else { return nil }
        return Stamp.day(moved, calendar)
    }

    /// The start of the minute that `date` falls in.
    public static func minute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    /// The start of the second that `date` falls in.
    public static func second(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    /// UTC midnight of a calendar day, nil when the day does not exist (2026-02-30 would roll over).
    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date? {
        guard let found = utc.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let back = utc.dateComponents([.year, .month, .day], from: found)
        return back.year == year && back.month == month && back.day == day ? found : nil
    }

    /// The whole match followed by its groups ("" for a group that did not take part); nil when the
    /// pattern does not match all of `text`.
    private static func matchGroups(_ pattern: NSRegularExpression?, _ text: String) -> [String]? {
        let whole = NSRange(text.startIndex..., in: text)
        guard let pattern, let match = pattern.firstMatch(in: text, options: [.anchored], range: whole),
              match.range == whole else { return nil }
        let nsText = text as NSString
        return (0..<match.numberOfRanges).map { index in
            let range = match.range(at: index)
            return range.location == NSNotFound ? "" : nsText.substring(with: range)
        }
    }
}
