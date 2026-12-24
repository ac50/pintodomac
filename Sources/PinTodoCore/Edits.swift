import Foundation

/// The fields an editor shows (5.5): as shown when it opened, or as the user left them.
public struct EditorValues: Equatable {
    public var title: String
    public var remindAt: Date?
    public var dueAt: Date?
    public var urgency: Int
    public var importance: Int

    public init(title: String, remindAt: Date?, dueAt: Date?, urgency: Int, importance: Int) {
        self.title = title
        self.remindAt = remindAt
        self.dueAt = dueAt
        self.urgency = urgency
        self.importance = importance
    }

    public init(_ todo: Todo) {
        self.init(title: todo.title, remindAt: todo.remindAt, dueAt: todo.dueAt,
                  urgency: todo.urgency, importance: todo.importance)
    }
}

/// Local edits (5.5): each one takes one stamp, and only a value that really changes gets it.
extension Board {
    /// A new todo from one operation (one stamp for every field), auto-placed (5.6).
    /// A title that is blank after trimming adds nothing.
    public mutating func add(_ id: UUID, title: String, urgency: Int = 2, importance: Int = 2,
                             at now: Date, calendar: Calendar) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, todo(id) == nil else { return }
        let stamp = nextStamp(at: now)
        let created = Todo(id: id, title: trimmed, createdAt: WireTime.second(now),
                           urgency: urgency, importance: importance,
                           stamps: Dictionary(uniqueKeysWithValues: TodoField.allCases.map { ($0, stamp) }),
                           pending: Set(TodoField.allCases))
        let others = order(at: now, calendar: calendar)
        let neighbours = Board.slot(for: created, in: others, at: now, calendar: calendar)
        todos.append(created)
        insert(id, between: neighbours.before, and: neighbours.after, in: others, stamp: stamp)
    }

    public mutating func rename(_ id: UUID, to title: String, at now: Date, calendar: Calendar) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = todos.firstIndex(where: { $0.id == id }),
              !trimmed.isEmpty, trimmed != todos[index].title else { return }
        todos[index].title = trimmed
        mark(.title, of: id, stamp: nextStamp(at: now))
    }

    /// Commits each field where `left` differs from `opened` and from the record, all with one stamp.
    /// Returns the fields that changed. No placement.
    @discardableResult
    public mutating func commit(_ id: UUID, opened: EditorValues, left: EditorValues,
                                at now: Date, calendar: Calendar) -> Set<TodoField> {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return [] }
        let record = todos[index]
        var changes: [TodoField: (inout Todo) -> Void] = [:]
        if left.title != opened.title {
            let title = left.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty && title != record.title { changes[.title] = { $0.title = title } }
        }
        if left.remindAt != opened.remindAt {
            let time = left.remindAt.map(WireTime.minute)
            if time != record.remindAt { changes[.remindAt] = { $0.remindAt = time } }
        }
        if left.dueAt != opened.dueAt {
            let time = left.dueAt.map(WireTime.minute)
            if time != record.dueAt { changes[.dueAt] = { $0.dueAt = time } }
        }
        if left.urgency != opened.urgency && left.urgency != record.urgency {
            changes[.urgency] = { $0.urgency = left.urgency }
        }
        if left.importance != opened.importance && left.importance != record.importance {
            changes[.importance] = { $0.importance = left.importance }
        }
        if changes.isEmpty { return [] }
        let stamp = nextStamp(at: now)
        for (field, apply) in changes {
            apply(&todos[index])
            mark(field, of: id, stamp: stamp)
        }
        return Set(changes.keys)
    }

    /// The end of an editor (5.6): commit, then place once if urgency, importance, remindAt or dueAt
    /// changed, or 每天必做 was switched while it was open.
    public mutating func finishEditing(_ id: UUID, opened: EditorValues, left: EditorValues, dailyToggled: Bool,
                                       at now: Date, calendar: Calendar) {
        let changed = commit(id, opened: opened, left: left, at: now, calendar: calendar)
        if dailyToggled || !changed.isDisjoint(with: [.urgency, .importance, .remindAt, .dueAt]) {
            place(id, at: now, calendar: calendar)
        }
    }

    /// Switching 每天必做 (5.5). Does not use Todo.setDaily, which makes no stamps.
    public mutating func setDaily(_ id: UUID, _ value: Bool, at now: Date, calendar: Calendar) {
        guard let index = todos.firstIndex(where: { $0.id == id }), todos[index].isDaily != value else { return }
        let stamp = nextStamp(at: now)
        let record = todos[index]
        if record.isDaily && !value {
            // The times move onto today, worked out while the todo still counts as daily.
            let remind = record.occurrence(of: record.remindAt, on: now, calendar: calendar)
            let due = record.occurrence(of: record.dueAt, on: now, calendar: calendar)
            if remind != record.remindAt {
                todos[index].remindAt = remind
                mark(.remindAt, of: id, stamp: stamp)
            }
            if due != record.dueAt {
                todos[index].dueAt = due
                mark(.dueAt, of: id, stamp: stamp)
            }
        }
        todos[index].isDaily = value
        mark(.isDaily, of: id, stamp: stamp)
        if let completed = record.completedAt, !calendar.isDate(completed, inSameDayAs: now) {
            todos[index].completedAt = nil
        }
        mark(.completedAt, of: id, stamp: stamp)
    }

    public mutating func delete(_ id: UUID, at now: Date, calendar: Calendar) {
        guard let index = todos.firstIndex(where: { $0.id == id }), todos[index].deletedAt == nil else { return }
        todos[index].deletedAt = WireTime.second(now)
        mark(.deletedAt, of: id, stamp: nextStamp(at: now))
    }
}

extension EditorValues {
    /// What an open editor shows once 每天必做 has been switched (5.5); `before` and `after` are the record on
    /// either side of Board.setDaily at `now`. A time the user has not touched (left == opened) follows the record.
    /// A touched time stays touched, so the end of the editor still commits it; on daily → one-off it moves onto
    /// today at the clock time the user chose, as the record's own times do, not onto the date it was first set on.
    public static func followingDailySwitch(opened: EditorValues, left: EditorValues, before: Todo, after: Todo,
                                            at now: Date, calendar: Calendar)
        -> (opened: EditorValues, left: EditorValues) {
        var opened = opened
        var left = left
        let toOneOff = before.isDaily && !after.isDaily
        if left.remindAt == opened.remindAt {
            opened.remindAt = after.remindAt
            left.remindAt = after.remindAt
        } else if toOneOff {
            left.remindAt = before.occurrence(of: left.remindAt, on: now, calendar: calendar)
        }
        if left.dueAt == opened.dueAt {
            opened.dueAt = after.dueAt
            left.dueAt = after.dueAt
        } else if toOneOff {
            left.dueAt = before.occurrence(of: left.dueAt, on: now, calendar: calendar)
        }
        return (opened, left)
    }
}
