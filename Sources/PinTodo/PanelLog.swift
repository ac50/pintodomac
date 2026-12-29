import Foundation

/// A small diagnostic record of what the panel window went through (screens changing, waking,
/// showing, recovering), in panel.log in the data directory. Rotated to panel.log.1 past 256 KB.
final class PanelLog {
    /// The size in bytes (256 KB) past which the file is moved aside before the next line.
    private static let limit = 262_144

    private let file: URL
    /// Where the file is moved aside to; only the latest one is kept.
    private let previous: URL
    private let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .autoupdatingCurrent
        return formatter
    }()

    init(directory: URL) {
        file = directory.appendingPathComponent("panel.log")
        previous = directory.appendingPathComponent("panel.log.1")
    }

    /// Appends one line: an ISO 8601 local time, the event name, then `details`.
    func write(_ event: String, _ details: String) {
        let line = "\(formatter.string(from: Date())) \(event) \(details)\n"
        do {
            try rotate()
            try append(Data(line.utf8))
        } catch {
            // Only a diagnostic: a line that cannot be written is left out.
            NSLog("PinTodo: %@", String(describing: error))
        }
    }

    /// Moves a file past `limit` to panel.log.1, in place of the one there.
    private func rotate() throws {
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        guard size > Self.limit else { return }
        if FileManager.default.fileExists(atPath: previous.path) {
            try FileManager.default.removeItem(at: previous)
        }
        try FileManager.default.moveItem(at: file, to: previous)
    }

    private func append(_ data: Data) throws {
        guard FileManager.default.fileExists(atPath: file.path) else {
            try data.write(to: file)
            return
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }
}
