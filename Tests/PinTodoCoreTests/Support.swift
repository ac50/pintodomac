import Foundation

/// The calendar every test uses: Gregorian, UTC+8, no daylight saving.
let cal: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
    return calendar
}()

/// Parses "2026-12-09 18:00" or "2026-12-09 18:00:37" in the test calendar.
func at(_ text: String) -> Date {
    let formatter = DateFormatter()
    formatter.calendar = cal
    formatter.timeZone = cal.timeZone
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = text.count > 16 ? "yyyy-MM-dd HH:mm:ss" : "yyyy-MM-dd HH:mm"
    return formatter.date(from: text)!
}
