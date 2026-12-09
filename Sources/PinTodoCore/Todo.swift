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
    public func occurrence(of time: Date?, on day: Date, calendar: Calendar) -> Date? {
        nil
    }

    public func status(at now: Date, calendar: Calendar) -> TodoStatus {
        .normal
    }

    public mutating func setDaily(_ daily: Bool, at now: Date, calendar: Calendar) {
    }
}
