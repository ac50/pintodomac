import Foundation

public struct Storage {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public func load() -> TodoList? {
        nil
    }

    public func save(_ list: TodoList) throws {
    }

    public func appendHistory(_ lines: [String]) throws {
    }
}
