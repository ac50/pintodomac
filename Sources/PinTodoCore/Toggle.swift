import Foundation

/// Ticking and unticking (5.3): the todo and the day's result row change under one stamp.
extension Board {
    /// completedAt = now, and the (todo, local day of now) row written whole as a snapshot; one stamp for all.
    /// A missing or deleted todo changes nothing.
    public mutating func tick(_ id: UUID, at now: Date, calendar: Calendar) {
        guard let index = todos.firstIndex(where: { $0.id == id }), todos[index].deletedAt == nil else { return }
        let completed = WireTime.second(now)
        let stamp = nextStamp(at: now)
        todos[index].completedAt = completed
        mark(.completedAt, of: id, stamp: stamp)
        let row = Board.snapshot(of: todos[index], day: Stamp.day(now, calendar), completedAt: completed,
                                 stamp: stamp, calendar: calendar)
        if let at = results.firstIndex(where: { $0.key == row.key }) {
            results[at] = row
        } else {
            results.append(row)
        }
    }

    /// completedAt = nil. Today's row: only its completedAt changes (and only it is stamped);
    /// with no row for today, a new snapshot row with completedAt nil.
    /// A missing or deleted todo changes nothing.
    public mutating func untick(_ id: UUID, at now: Date, calendar: Calendar) {
        guard let index = todos.firstIndex(where: { $0.id == id }), todos[index].deletedAt == nil else { return }
        let stamp = nextStamp(at: now)
        todos[index].completedAt = nil
        mark(.completedAt, of: id, stamp: stamp)
        let day = Stamp.day(now, calendar)
        let key = RecordKey(todoId: id, day: day)
        if let at = results.firstIndex(where: { $0.key == key }) {
            results[at].completedAt = nil
            results[at].stamps[.completedAt] = stamp
            results[at].pending.insert(.completedAt)
            results[at].rejected = false
        } else {
            results.append(Board.snapshot(of: todos[index], day: day, completedAt: nil,
                                          stamp: stamp, calendar: calendar))
        }
    }

    /// What the round button does: untick when isDone(at:calendar:), otherwise tick.
    public mutating func toggle(_ id: UUID, at now: Date, calendar: Calendar) {
        guard let todo = todo(id) else { return }
        if todo.isDone(at: now, calendar: calendar) {
            untick(id, at: now, calendar: calendar)
        } else {
            tick(id, at: now, calendar: calendar)
        }
    }

    /// The row for (todo, day) as the todo is now, remindAt and dueAt as they take effect on that day;
    /// all seven stamps `stamp`, all seven fields pending, not rejected.
    static func snapshot(of todo: Todo, day: String, completedAt: Date?, stamp: Int64, calendar: Calendar) -> DayResult {
        let start = WireTime.start(ofDay: day, calendar: calendar)
        return DayResult(todoId: todo.id, day: day, title: todo.title, isDaily: todo.isDaily,
                         urgency: todo.urgency, importance: todo.importance,
                         remindAt: start.flatMap { todo.occurrence(of: todo.remindAt, on: $0, calendar: calendar) },
                         dueAt: start.flatMap { todo.occurrence(of: todo.dueAt, on: $0, calendar: calendar) },
                         completedAt: completedAt,
                         stamps: Dictionary(uniqueKeysWithValues: ResultField.allCases.map { ($0, stamp) }),
                         pending: Set(ResultField.allCases))
    }
}
