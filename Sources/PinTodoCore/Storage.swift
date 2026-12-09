import Foundation

/// The two data files: `todos.json` holds the current state, `history.csv` grows by
/// the rows of each day that ends.
public struct Storage {
    public let directory: URL

    private var stateFile: URL { directory.appendingPathComponent("todos.json") }
    private var historyFile: URL { directory.appendingPathComponent("history.csv") }

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// The saved state, or nil when there is none. A file that cannot be read is
    /// renamed and kept, so the next save does not silently replace it.
    public func load() -> TodoList? {
        guard let data = try? Data(contentsOf: stateFile) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let list = try? decoder.decode(TodoList.self, from: data) { return list }

        let stamp = Stamp.string(Date(), "yyyyMMdd-HHmmss", Calendar(identifier: .gregorian))
        try? FileManager.default.moveItem(
            at: stateFile, to: directory.appendingPathComponent("todos.corrupt-\(stamp).json"))
        return nil
    }

    public func save(_ list: TodoList) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(list).write(to: stateFile, options: .atomic)
    }

    public func appendHistory(_ lines: [String]) throws {
        guard !lines.isEmpty else { return }
        if !FileManager.default.fileExists(atPath: historyFile.path) {
            // The byte-order mark makes Excel read the file as UTF-8.
            try Data("\u{FEFF}\(History.header)\n".utf8).write(to: historyFile)
        }
        let handle = try FileHandle(forWritingTo: historyFile)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(lines.map { $0 + "\n" }.joined().utf8))
    }
}
