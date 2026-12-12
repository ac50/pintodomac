import Foundation

/// Everything the app remembers: the day the state belongs to, and the todos in the user's order.
public struct TodoList: Codable, Equatable {
    public var day: String
    public var todos: [Todo]

    public init(day: String, todos: [Todo] = []) {
        self.day = day
        self.todos = todos
    }

    // MARK: Order

    public var undone: [Todo] { todos.filter { !$0.isDone } }
    public var done: [Todo] { todos.filter { $0.isDone } }

    /// Reorders the undone todos the way SwiftUI's `onMove` describes it; done todos keep their slots.
    public mutating func moveUndone(from source: IndexSet, to destination: Int) {
        var order = undone
        guard source.allSatisfy({ order.indices.contains($0) }), (0...order.count).contains(destination) else { return }
        let moving = source.map { order[$0] }
        let target = destination - source.count(in: 0..<destination)
        for index in source.reversed() { order.remove(at: index) }
        order.insert(contentsOf: moving, at: target)

        var next = order.makeIterator()
        for index in todos.indices where !todos[index].isDone {
            if let todo = next.next() { todos[index] = todo }
        }
    }

    // MARK: Editing

    public mutating func add(_ title: String) {
        if let title = Self.cleaned(title) { todos.append(Todo(title: title)) }
    }

    public mutating func toggle(_ id: UUID, at now: Date) {
        edit(id) { $0.completedAt = $0.isDone ? nil : now }
    }

    public mutating func rename(_ id: UUID, to title: String) {
        if let title = Self.cleaned(title) { edit(id) { $0.title = title } }
    }

    public mutating func remove(_ id: UUID) {
        todos.removeAll { $0.id == id }
    }

    public mutating func update(_ todo: Todo) {
        edit(todo.id) { $0 = todo }
    }

    private mutating func edit(_ id: UUID, _ change: (inout Todo) -> Void) {
        if let index = todos.firstIndex(where: { $0.id == id }) { change(&todos[index]) }
    }

    /// A title without surrounding whitespace, or nil when nothing is left.
    private static func cleaned(_ title: String) -> String? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    // MARK: Alerts

    /// Whether an undone todo's reminder or deadline fell after `last`, up to and including `now`.
    public func hasAlert(after last: Date, upTo now: Date, calendar: Calendar) -> Bool {
        undone.contains { todo in
            [todo.remindAt, todo.dueAt].contains { time in
                guard let moment = todo.occurrence(of: time, on: now, calendar: calendar) else { return false }
                return last < moment && moment <= now
            }
        }
    }

    /// The most urgent status among the todos at `now`: overdue, then reminding, otherwise normal.
    public func attention(at now: Date, calendar: Calendar) -> TodoStatus {
        let statuses = todos.map { $0.status(at: now, calendar: calendar) }
        if statuses.contains(.overdue) { return .overdue }
        if statuses.contains(.reminding) { return .reminding }
        return .normal
    }
}

// MARK: Closing a day

extension TodoList {
    /// Closes every day before the day of `now` and returns the history rows to append:
    /// one per daily todo for each day, and one per one-off on the day it was completed.
    /// Dailies start each new day undone; completed one-offs leave the list.
    public mutating func settle(at now: Date, calendar: Calendar) -> [String] {
        let today = Stamp.day(now, calendar)
        guard var date = Stamp.noon(ofDay: day, calendar) else {
            day = today
            return []
        }
        var lines: [String] = []
        var closing = Stamp.day(date, calendar)
        while closing < today {
            lines += todos.filter { $0.isDaily || $0.isDone }
                .map { History.line(for: $0, day: closing, calendar: calendar) }
            todos.removeAll { $0.isDone && !$0.isDaily }
            for index in todos.indices { todos[index].completedAt = nil }
            date = calendar.date(byAdding: .day, value: 1, to: date) ?? now
            closing = Stamp.day(date, calendar)
            day = closing
        }
        return lines
    }
}
