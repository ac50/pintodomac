import Foundation

/// Everything the app remembers: the day the state belongs to, and the todos in the user's order.
public struct TodoList: Codable, Equatable {
    public var day: String
    public var todos: [Todo]

    public init(day: String, todos: [Todo] = []) {
        self.day = day
        self.todos = todos
    }

    public var undone: [Todo] { [] }
    public var done: [Todo] { [] }

    public mutating func add(_ title: String) {
    }

    public mutating func toggle(_ id: UUID, at now: Date) {
    }

    public mutating func rename(_ id: UUID, to title: String) {
    }

    public mutating func remove(_ id: UUID) {
    }

    public mutating func update(_ todo: Todo) {
    }

    public mutating func moveUndone(from source: IndexSet, to destination: Int) {
    }

    public func hasAlert(after last: Date, upTo now: Date, calendar: Calendar) -> Bool {
        false
    }
}
