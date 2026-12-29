import Foundation

/// What belongs to this Mac only (state.json, 5.10).
public struct DeviceState: Equatable {
    public var deviceId: String?
    public var epoch: String?
    public var lastSeq: Int64
    public var clock: Int64
    public var lastClosedDay: String?

    public init(deviceId: String? = nil, epoch: String? = nil, lastSeq: Int64 = 0, clock: Int64 = 0,
                lastClosedDay: String? = nil) {
        self.deviceId = deviceId
        self.epoch = epoch
        self.lastSeq = lastSeq
        self.clock = clock
        self.lastClosedDay = lastClosedDay
    }
}

/// Everything the app holds: all todos, all results, and this Mac's own state.
public struct Board: Equatable {
    public var todos: [Todo]
    public var results: [DayResult]
    public var state: DeviceState

    public init(todos: [Todo] = [], results: [DayResult] = [], state: DeviceState = DeviceState()) {
        self.todos = todos
        self.results = results
        self.state = state
    }

    public func todo(_ id: UUID) -> Todo? {
        return todos.first { $0.id == id }
    }

    /// The full order (5.6): every shown todo, done or not, by position bytes, ties by id.
    public func order(at now: Date, calendar: Calendar) -> [Todo] {
        return todos.filter { $0.isShown(at: now, calendar: calendar) }.sorted { a, b in
            if a.position != b.position { return Position.less(a.position, b.position) }
            return Position.idLess(a.id, b.id)
        }
    }

    public func undone(at now: Date, calendar: Calendar) -> [Todo] {
        return order(at: now, calendar: calendar).filter { !$0.isDone(at: now, calendar: calendar) }
    }

    public func done(at now: Date, calendar: Calendar) -> [Todo] {
        return order(at: now, calendar: calendar).filter { $0.isDone(at: now, calendar: calendar) }
    }

    /// Shown, undone todos whose reminder or deadline falls in (last, now], in display order.
    public func alerts(after last: Date, upTo now: Date, calendar: Calendar) -> [UUID] {
        return undone(at: now, calendar: calendar).filter { todo in
            [todo.remindAt, todo.dueAt].contains { time in
                guard let moment = todo.occurrence(of: time, on: now, calendar: calendar) else { return false }
                return last < moment && moment <= now
            }
        }.map { $0.id }
    }

    /// The most urgent status among shown, undone todos: overdue, then reminding, otherwise normal.
    public func attention(at now: Date, calendar: Calendar) -> TodoStatus {
        let statuses = undone(at: now, calendar: calendar).map { $0.status(at: now, calendar: calendar) }
        if statuses.contains(.overdue) { return .overdue }
        if statuses.contains(.reminding) { return .reminding }
        return .normal
    }
}

extension Board {
    /// max(now in whole milliseconds, clock + 1); the clock moves to it (5.5).
    public mutating func nextStamp(at now: Date) -> Int64 {
        let milliseconds = Int64((now.timeIntervalSince1970 * 1000).rounded())
        let stamp = max(milliseconds, state.clock + 1)
        state.clock = stamp
        return stamp
    }

    /// Sets the stamp of one field, marks it pending and clears rejected (5.9 local change).
    mutating func mark(_ field: TodoField, of id: UUID, stamp: Int64) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].stamps[field] = stamp
        todos[index].pending.insert(field)
        todos[index].rejected = false
    }
}

extension Todo {
    /// A daily is done when completedAt falls on today; a one-off whenever completedAt is set.
    public func isDone(at now: Date, calendar: Calendar) -> Bool {
        guard let completedAt else { return false }
        return isDaily ? calendar.isDate(completedAt, inSameDayAs: now) : true
    }

    /// Not deleted, and daily, or undone, or completed today.
    public func isShown(at now: Date, calendar: Calendar) -> Bool {
        if deletedAt != nil { return false }
        if isDaily { return true }
        guard let completedAt else { return true }
        return calendar.isDate(completedAt, inSameDayAs: now)
    }
}
