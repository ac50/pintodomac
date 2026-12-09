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
