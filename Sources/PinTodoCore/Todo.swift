import Foundation

/// One thing to do. A daily todo uses only the time of day of `remindAt` and `dueAt`.
public struct Todo: Codable, Identifiable, Equatable {
    public var id: UUID
    public var title: String
    public var isDaily: Bool
    public var remindAt: Date?
    public var dueAt: Date?
    public var completedAt: Date?

    public init(id: UUID = UUID(), title: String, isDaily: Bool = false,
                remindAt: Date? = nil, dueAt: Date? = nil, completedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.isDaily = isDaily
        self.remindAt = remindAt
        self.dueAt = dueAt
        self.completedAt = completedAt
    }

    public var isDone: Bool { completedAt != nil }
}

public enum TodoStatus {
    case normal, reminding, overdue, done
}

extension Todo {
    /// When a stored time takes effect on `day`, with the seconds dropped. A daily todo
    /// repeats its time of day on every day; a one-off keeps its own date.
    public func occurrence(of time: Date?, on day: Date, calendar: Calendar) -> Date? {
        guard let time else { return nil }
        let clock = calendar.dateComponents([.hour, .minute], from: time)
        guard let hour = clock.hour, let minute = clock.minute else { return nil }
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: isDaily ? day : time)
    }

    public func status(at now: Date, calendar: Calendar) -> TodoStatus {
        if isDone { return .done }
        if let due = occurrence(of: dueAt, on: now, calendar: calendar), due <= now { return .overdue }
        if let remind = occurrence(of: remindAt, on: now, calendar: calendar), remind <= now { return .reminding }
        return .normal
    }

    /// Switching a daily todo to a one-off moves its times onto the day of `now`,
    /// so they do not keep the stale date they were first set on.
    public mutating func setDaily(_ daily: Bool, at now: Date, calendar: Calendar) {
        if isDaily && !daily {
            remindAt = occurrence(of: remindAt, on: now, calendar: calendar)
            dueAt = occurrence(of: dueAt, on: now, calendar: calendar)
        }
        isDaily = daily
    }
}
