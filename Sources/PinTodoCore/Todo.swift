import Foundation

/// The fields of a todo that carry a stamp (design 5.2); `id` and `createdAt` never change and have none.
public enum TodoField: String, CaseIterable, Codable {
    case title, isDaily, remindAt, dueAt, completedAt, urgency, importance, position, deletedAt

    /// Every field at stamp 0.
    public static let zeroStamps: [TodoField: Int64] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Int64(0)) })
}

/// One thing to do. A daily todo uses only the time of day of `remindAt` and `dueAt`.
public struct Todo: Codable, Identifiable, Equatable {
    public var id: UUID
    public var title: String
    public var isDaily: Bool
    public var remindAt: Date?
    public var dueAt: Date?
    public var completedAt: Date?
    public var createdAt: Date
    /// 1 low, 2 medium, 3 high.
    public var urgency: Int
    public var importance: Int
    /// The manual order key (Position).
    public var position: String
    /// A deleted todo keeps all its content and is no longer shown.
    public var deletedAt: Date?
    /// When each field last changed, in milliseconds (design 5.5); always has all nine keys.
    public var stamps: [TodoField: Int64]
    /// The fields changed here that the server has not taken yet.
    public var pending: Set<TodoField>
    /// The server turned this record down; it is not sent again until it changes here (design 5.9).
    public var rejected: Bool

    public init(id: UUID = UUID(), title: String, isDaily: Bool = false,
                remindAt: Date? = nil, dueAt: Date? = nil, completedAt: Date? = nil,
                createdAt: Date = Date(timeIntervalSince1970: 0), urgency: Int = 2, importance: Int = 2,
                position: String = "V", deletedAt: Date? = nil,
                stamps: [TodoField: Int64] = TodoField.zeroStamps, pending: Set<TodoField> = [], rejected: Bool = false) {
        self.id = id
        self.title = title
        self.isDaily = isDaily
        self.remindAt = remindAt
        self.dueAt = dueAt
        self.completedAt = completedAt
        self.createdAt = createdAt
        self.urgency = urgency
        self.importance = importance
        self.position = position
        self.deletedAt = deletedAt
        self.stamps = stamps
        self.pending = pending
        self.rejected = rejected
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
        if isDone(at: now, calendar: calendar) { return .done }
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
