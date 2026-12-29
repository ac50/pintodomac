import Foundation

/// 定时展开 (timed-open design 3): the panel opens on its own every so many minutes, counted from midnight.
public struct TimedOpen {
    /// Minutes between two openings, in menu order; 0 is off.
    public static let choices: [Int] = [0, 10, 15, 20, 30, 60, 120, 180]
    /// How long the panel stays open when the pointer does not come.
    public static let stay: TimeInterval = 10

    /// The minute of the last yes.
    private var lastDue: Date?

    public init() {}

    /// The menu's words for one of the choices.
    public static func label(_ minutes: Int) -> String {
        switch minutes {
        case 0: return "关"
        case 60: return "每到整点"
        case let whole where whole % 60 == 0: return "每 \(whole / 60) 小时"
        default: return "每 \(minutes) 分钟"
        }
    }

    /// Whether the panel opens now: `now` is in a minute it opens in, and the answer was not yes in this
    /// minute before. Waking sends two notices, and the system may then set the clock: each asks again.
    public mutating func isDue(every minutes: Int, at now: Date, calendar: Calendar) -> Bool {
        let clock = calendar.dateComponents([.hour, .minute], from: now)
        guard minutes > 0, let hour = clock.hour, let minute = clock.minute,
              (hour * 60 + minute) % minutes == 0 else { return false }
        let current = WireTime.minute(now)
        guard current != lastDue else { return false }
        lastDue = current
        return true
    }
}
