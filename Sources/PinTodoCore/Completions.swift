import Foundation

/// One completion: a line of the 已完成 page (done-page design 5.3).
public struct Completion: Identifiable, Equatable {
    public let todoId: UUID
    /// yyyy-MM-dd
    public let day: String
    public let title: String
    public let isDaily: Bool
    public let urgency: Int
    public let importance: Int
    public let completedAt: Date
    /// When the todo was made; nil when this Mac does not have the todo.
    public let createdAt: Date?

    public init(todoId: UUID, day: String, title: String, isDaily: Bool, urgency: Int, importance: Int,
                completedAt: Date, createdAt: Date?) {
        self.todoId = todoId
        self.day = day
        self.title = title
        self.isDaily = isDaily
        self.urgency = urgency
        self.importance = importance
        self.completedAt = completedAt
        self.createdAt = createdAt
    }

    public var id: RecordKey { RecordKey(todoId: todoId, day: day) }
}

/// Which days of a deleted todo are gone: the local day it was deleted on and every later one.
/// The one rule behind history.csv's unfinished lines and the 已完成 page. (internal)
struct Deletions {
    private let deletedOn: [UUID: String]

    init(_ todos: [Todo], calendar: Calendar) {
        let days = Stamp.formatter("yyyy-MM-dd", calendar)
        deletedOn = Dictionary(todos.compactMap { todo in
            todo.deletedAt.map { (todo.id, days.string(from: $0)) }
        }, uniquingKeysWith: { first, _ in first })
    }

    func covers(_ todoId: UUID, _ day: String) -> Bool {
        guard let deleted = deletedOn[todoId] else { return false }
        return day >= deleted
    }
}

extension Board {
    /// Every completion, in no particular order (5.3).
    public func completions(calendar: Calendar) -> [Completion] {
        let createdAt = Dictionary(todos.map { ($0.id, $0.createdAt) }, uniquingKeysWith: { first, _ in first })
        // As the todo was when it was done: a later rename or change of level does not touch the row.
        let recorded = results.compactMap { row -> Completion? in
            guard let completedAt = row.completedAt else { return nil }
            return Completion(todoId: row.todoId, day: row.day, title: row.title, isDaily: row.isDaily,
                              urgency: row.urgency, importance: row.importance,
                              completedAt: completedAt, createdAt: createdAt[row.todoId])
        }
        // A todo that is done but whose row is missing (a broken results file, or one not synced yet) would be on
        // no page. The same moment counts as the same completion: its local day changes with the time zone.
        let recordedByTodo = Dictionary(grouping: recorded, by: { $0.todoId })
        let days = Stamp.formatter("yyyy-MM-dd", calendar)
        let unrecorded = todos.compactMap { todo -> Completion? in
            guard let completedAt = todo.completedAt else { return nil }
            let day = days.string(from: completedAt)
            let known = recordedByTodo[todo.id] ?? []
            if known.contains(where: { $0.day == day || $0.completedAt == completedAt }) { return nil }
            return Completion(todoId: todo.id, day: day, title: todo.title, isDaily: todo.isDaily,
                              urgency: todo.urgency, importance: todo.importance,
                              completedAt: completedAt, createdAt: todo.createdAt)
        }
        let deletions = Deletions(todos, calendar: calendar)
        return (recorded + unrecorded).filter { !deletions.covers($0.todoId, $0.day) }
    }

    /// Whether the circle of this line can be clicked (5.7).
    public func canUntick(_ completion: Completion, at now: Date, calendar: Calendar) -> Bool {
        guard completion.day == Stamp.day(now, calendar),
              let todo = todo(completion.todoId), todo.deletedAt == nil,
              let completedAt = todo.completedAt else { return false }
        return calendar.isDate(completedAt, inSameDayAs: now)
    }

    /// The click on it: unticks the todo when canUntick holds at `now`, otherwise changes nothing.
    public mutating func untick(_ completion: Completion, at now: Date, calendar: Calendar) {
        guard canUntick(completion, at: now, calendar: calendar) else { return }
        untick(completion.todoId, at: now, calendar: calendar)
    }
}
