import Foundation

/// The data directory (design 5.10): todos.json, results-<year>.json and state.json hold the records,
/// history.csv is the export written whole from them.
public struct Storage {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
}

// Version 2 files (design 5.10): todos.json, results-<year>.json and state.json.
extension Storage {
    private var todosV2File: URL { directory.appendingPathComponent("todos.json") }
    private var historyV2File: URL { directory.appendingPathComponent("history.csv") }
    private var deviceStateFile: URL { directory.appendingPathComponent("state.json") }

    /// Reads todos.json, every results-<year>.json (years ascending) and state.json. Never fails. A data file
    /// that is missing, unreadable or not version 2 starts its part empty and resets lastSeq to 0 and epoch
    /// to nil; state.json is rewritten at once when that changed them. The clock is raised to the largest
    /// stamp in the records.
    public func loadBoard() -> Board {
        var board = Board()
        board.state = readDeviceState()
        let stateOnDisk = board.state
        var startOver = false

        switch readRecords(todosV2File, key: "todos", movingV1To: "todos.v1.json", corruptPrefix: "todos") {
        case .records(let records):
            do { board.todos = try records.map { try Todo(wire: $0) } } catch {
                moveAside(todosV2File, as: "todos.corrupt-\(timeText()).json")
                startOver = true
            }
        case .missing, .moved:
            startOver = true
        }

        for name in resultFileNames() {
            let file = directory.appendingPathComponent(name)
            let year = String(name.dropFirst("results-".count).prefix(4))
            switch readRecords(file, key: "results", movingV1To: "results-\(year).v1.json",
                               corruptPrefix: "results-\(year)") {
            case .records(let records):
                do { board.results += try records.map { try DayResult(wire: $0) } } catch {
                    moveAside(file, as: "results-\(year).corrupt-\(timeText()).json")
                    startOver = true
                }
            case .missing, .moved:
                startOver = true
            }
        }

        if startOver {
            board.state.lastSeq = 0
            board.state.epoch = nil
        }
        var clock = board.state.clock
        for todo in board.todos { clock = max(clock, todo.stamps.values.max() ?? 0) }
        for result in board.results { clock = max(clock, result.stamps.values.max() ?? 0) }
        board.state.clock = clock
        // The moved-aside file is simply absent on the next load, which would then not start over again and
        // never fetch those records back (5.10); so the reset is kept now, not at the next state change.
        if startOver && (stateOnDisk.lastSeq != 0 || stateOnDisk.epoch != nil) {
            try? writeState(board.state)
        }
        return board
    }

    /// Writes only the files whose content differs from `old` (all when old is nil): todos.json, then each
    /// changed results-<year>.json, then state.json last. Every file is written whole and atomically.
    public func save(_ board: Board, over old: Board?) throws {
        // A missing todos.json is written even when nothing changed, or the next load would reset the sync position.
        if old == nil || old?.todos != board.todos || !FileManager.default.fileExists(atPath: todosV2File.path) {
            try writeJSON(["version": 2, "todos": board.todos.map { $0.wire(local: true) }] as [String: Any], to: todosV2File)
        }
        let years = resultsByYear(board.results)
        let oldYears = old.map { resultsByYear($0.results) }
        for year in years.keys.sorted() where oldYears?[year] != years[year] {
            let rows = (years[year] ?? []).map { $0.wire(local: true) }
            try writeJSON(["version": 2, "results": rows] as [String: Any],
                          to: directory.appendingPathComponent("results-\(year).json"))
        }
        if old?.state != board.state {
            try writeState(board.state)
        }
    }

    /// Replaces history.csv as a whole, atomically.
    public func writeHistory(_ csv: String) throws {
        try Data(csv.utf8).write(to: historyV2File, options: .atomic)
    }

    private enum RecordsRead {
        case records([Any])
        case missing
        /// The file was a version 1 file or not readable; it has been renamed.
        case moved
    }

    /// The records under `key` of a version 2 file. A version 1 file (an object without version 2) is renamed to
    /// `v1Name`, and history.csv with it when the file is todos.json. Anything else unreadable is renamed too.
    private func readRecords(_ file: URL, key: String, movingV1To v1Name: String, corruptPrefix: String) -> RecordsRead {
        guard FileManager.default.fileExists(atPath: file.path) else { return .missing }
        guard let data = try? Data(contentsOf: file), let object = try? Wire.object(data) as? [String: Any] else {
            moveAside(file, as: "\(corruptPrefix).corrupt-\(timeText()).json")
            return .moved
        }
        guard let version = object["version"].flatMap({ Wire.integer($0) }), version == 2 else {
            moveAside(file, as: v1Name)
            if file == todosV2File { moveAside(historyV2File, as: "history.v1.csv") }
            return .moved
        }
        guard let records = object[key] as? [Any] else {
            moveAside(file, as: "\(corruptPrefix).corrupt-\(timeText()).json")
            return .moved
        }
        return .records(records)
    }

    private func writeState(_ state: DeviceState) throws {
        try writeJSON(["deviceId": orNull(state.deviceId), "epoch": orNull(state.epoch),
                       "lastSeq": state.lastSeq, "clock": state.clock,
                       "lastClosedDay": orNull(state.lastClosedDay)] as [String: Any],
                      to: deviceStateFile)
    }

    private func readDeviceState() -> DeviceState {
        guard let data = try? Data(contentsOf: deviceStateFile),
              let object = try? Wire.object(data) as? [String: Any] else { return DeviceState() }
        return DeviceState(deviceId: object["deviceId"] as? String, epoch: object["epoch"] as? String,
                           lastSeq: object["lastSeq"].flatMap { Wire.integer($0) } ?? 0,
                           clock: object["clock"].flatMap { Wire.integer($0) } ?? 0,
                           lastClosedDay: object["lastClosedDay"] as? String)
    }

    private func resultFileNames() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.range(of: "^results-[0-9]{4}\\.json$", options: .regularExpression) != nil }.sorted()
    }

    /// Result rows grouped by the year in the first four characters of `day`, in board order.
    private func resultsByYear(_ results: [DayResult]) -> [String: [DayResult]] {
        return Dictionary(grouping: results) { String($0.day.prefix(4)) }
    }

    private func writeJSON(_ object: Any, to file: URL) throws {
        let data = try JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: file, options: .atomic)
    }

    private func orNull(_ text: String?) -> Any {
        guard let text else { return NSNull() }
        return text
    }

    private func timeText() -> String {
        return Stamp.string(Date(), "yyyyMMdd-HHmmss", Calendar(identifier: .gregorian))
    }

    /// Renames a file in the data directory; a taken name gets "-<time>" before its extension. Nothing
    /// happens when the file is not there.
    private func moveAside(_ file: URL, as name: String) {
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        var target = directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: target.path) {
            let extensionText = target.pathExtension
            let base = target.deletingPathExtension().lastPathComponent
            target = directory.appendingPathComponent("\(base)-\(timeText()).\(extensionText)")
        }
        try? FileManager.default.moveItem(at: file, to: target)
    }
}
