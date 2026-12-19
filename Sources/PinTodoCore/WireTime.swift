import Foundation

/// Times and days as they are written on the wire (design 5.4). Strict on purpose: the readers of the
/// system frameworks accept other ranges than the server and the Android client do.
public enum WireTime {
    private static let timePattern = try? NSRegularExpression(
        pattern: "^([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2}):([0-9]{2})(\\.[0-9]{1,9})?(Z|[+-][0-9]{2}:[0-9]{2})$")
    private static let dayPattern = try? NSRegularExpression(pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$")

    /// Seconds since 1970 of 0000-01-01T00:00:00Z and 9999-12-31T23:59:59Z: the years the wire allows.
    private static let earliest: TimeInterval = -62_167_219_200
    private static let latest: TimeInterval = 253_402_300_799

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
        let moment = midnight.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60 + second - offset))
        // The year is checked after the zone offset is applied, in UTC.
        guard moment.timeIntervalSince1970 >= earliest, moment.timeIntervalSince1970 <= latest else { return nil }
        return moment
    }

    /// "2026-12-12T12:41:07Z": UTC, whole seconds, the fraction dropped.
    public static func format(_ date: Date) -> String {
        // Built by hand: DateFormatter's era-based year has no year 0, and the wire always has 4 digits.
        let whole = Int(second(date).timeIntervalSince1970)
        let days = Int((Double(whole) / 86400).rounded(.down))
        let secondOfDay = whole - days * 86400
        let (year, month, day) = civil(fromDays: days)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02dZ", year, month, day,
                      secondOfDay / 3600, secondOfDay % 3600 / 60, secondOfDay % 60)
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

    /// UTC midnight of a calendar day (proleptic Gregorian, year 0 included), nil when the day does
    /// not exist (2026-02-30 would roll over).
    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date? {
        guard (1...12).contains(month), day >= 1 else { return nil }
        let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard day <= lengths[month - 1] else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(days(fromCivil: year, month, day) * 86400))
    }

    /// Days since 1970-01-01 of a proleptic Gregorian date.
    private static func days(fromCivil year: Int, _ month: Int, _ day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146097 + dayOfEra - 719468
    }

    /// The proleptic Gregorian date `days` after 1970-01-01.
    private static func civil(fromDays days: Int) -> (Int, Int, Int) {
        let z = days + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let dayOfEra = z - era * 146097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shifted = (5 * dayOfYear + 2) / 153
        let day = dayOfYear - (153 * shifted + 2) / 5 + 1
        let month = shifted < 10 ? shifted + 3 : shifted - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, day)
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
