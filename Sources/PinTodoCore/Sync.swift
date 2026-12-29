import Foundation

/// One POST /v1/sync (design 5.8).
public struct SyncRequest: Equatable {
    public var deviceId: String
    public var since: Int64
    public var todos: [Todo]
    public var results: [DayResult]

    public init(deviceId: String, since: Int64, todos: [Todo], results: [DayResult]) {
        self.deviceId = deviceId
        self.since = since
        self.todos = todos
        self.results = results
    }

    /// The /v1/sync body (5.8); records in wire form without the local keys.
    public func wire() -> [String: Any] {
        return [
            "deviceId": deviceId,
            "since": since,
            "todos": todos.map { $0.wire(local: false) },
            "results": results.map { $0.wire(local: false) },
        ]
    }
}

/// The 200 answer of /v1/sync (design 5.8).
public struct SyncResponse: Equatable {
    public var epoch: String
    public var seq: Int64
    public var more: Bool
    public var todos: [Todo]
    public var results: [DayResult]
    /// Read leniently: entries that cannot name a local record are dropped; "reason" is not kept.
    public var rejected: [RecordKey]
    public var clock: Int64

    /// Reads a 200 answer of /v1/sync: epoch, seq, more, clock and the records as strictly as records;
    /// "rejected" leniently, so an odd rejected entry never makes the answer unreadable.
    public init(wire object: Any) throws {
        guard let object = object as? [String: Any] else { throw WireError(description: "response is not an object") }
        guard let epoch = object["epoch"] as? String else { throw WireError(description: "epoch is not a string") }
        guard let more = object["more"].flatMap({ Wire.bool($0) }) else { throw WireError(description: "more is not a boolean") }
        guard let todos = object["todos"] as? [Any] else { throw WireError(description: "todos is not an array") }
        guard let results = object["results"] as? [Any] else { throw WireError(description: "results is not an array") }
        guard let rejected = object["rejected"] as? [Any] else { throw WireError(description: "rejected is not an array") }
        self.epoch = epoch
        self.seq = try SyncResponse.integer(object, "seq")
        self.more = more
        self.todos = try todos.map { try Todo(wire: $0) }
        self.results = try results.map { try DayResult(wire: $0) }
        self.rejected = rejected.compactMap { SyncResponse.rejectedKey($0) }
        self.clock = try SyncResponse.integer(object, "clock")
    }

    private static func integer(_ object: [String: Any], _ key: String) throws -> Int64 {
        guard let number = object[key].flatMap({ Wire.integer($0) }) else {
            throw WireError(description: "\(key) is not an integer")
        }
        return number
    }

    /// The record one "rejected" entry names; nil when it cannot name one. The day is taken as the server
    /// echoes it, unchecked; a result entry without a string day is dropped, as nil would name the todo.
    private static func rejectedKey(_ entry: Any) -> RecordKey? {
        guard let object = entry as? [String: Any] else { return nil }
        switch object["kind"] as? String {
        case "todo":
            guard let text = object["id"] as? String, let id = UUID(uuidString: text) else { return nil }
            return RecordKey(todoId: id, day: nil)
        case "result":
            guard let text = object["todoId"] as? String, let id = UUID(uuidString: text),
                  let day = object["day"] as? String else { return nil }
            return RecordKey(todoId: id, day: day)
        default:
            return nil
        }
    }
}

/// One record as it went out: which record, and its stamps at that moment (field name → stamp).
public struct SentRecord: Equatable {
    public var key: RecordKey
    public var stamps: [String: Int64]

    public init(key: RecordKey, stamps: [String: Int64]) {
        self.key = key
        self.stamps = stamps
    }
}

/// The records of one request, and what they looked like when they went out.
public struct SyncBatch: Equatable {
    public var todos: [Todo]
    public var results: [DayResult]
    public var sent: [SentRecord]
}

/// What applying a response led to.
public struct ApplyOutcome: Equatable {
    /// The server's data had been replaced, so everything here was marked to go up again (5.9 重新开始).
    public var restart: Bool
    /// Sync once more right away (5.9 同步一次, step 3).
    public var syncAgain: Bool
}

/// The data side of syncing once (5.9): what goes out, and how the answer is laid over the board.
extension Board {
    public static let batchLimit = 200

    /// Up to `limit` records that have pending fields and no rejected mark (5.9 同步一次, step 1).
    /// A todo goes in one group with its own such rows; rows whose todo is not going out are a group each,
    /// after all the todos. Groups go in whole while they fit; one bigger than an empty batch is cut to `limit`.
    public func outgoing(limit: Int = Board.batchLimit) -> SyncBatch {
        let queuedTodos = todos.filter { $0.isQueued }
        let queuedRows = results.filter { $0.isQueued }
        let rowsByTodo = Dictionary(grouping: queuedRows, by: { $0.todoId })
        let goingIds = Set(queuedTodos.map { $0.id })
        var groups: [(todo: Todo?, rows: [DayResult])] = []
        for todo in queuedTodos { groups.append((todo: todo, rows: rowsByTodo[todo.id] ?? [])) }
        for row in queuedRows where !goingIds.contains(row.todoId) { groups.append((todo: nil, rows: [row])) }

        var batch = SyncBatch(todos: [], results: [], sent: [])
        for group in groups {
            let room = limit - batch.todos.count - batch.results.count
            let size = (group.todo == nil ? 0 : 1) + group.rows.count
            if size <= room {
                if let todo = group.todo { batch.todos.append(todo) }
                batch.results += group.rows
                continue
            }
            if batch.todos.isEmpty && batch.results.isEmpty && room > 0 {
                if let todo = group.todo { batch.todos.append(todo) }
                batch.results += group.rows.prefix(room - batch.todos.count)
            }
            break
        }
        batch.sent = batch.todos.map { SentRecord(key: $0.key, stamps: stampsByName($0.stamps)) }
            + batch.results.map { SentRecord(key: $0.key, stamps: stampsByName($0.stamps)) }
        return batch
    }

    /// 5.9 同步一次, step 2, and 重新开始.
    public mutating func apply(_ response: SyncResponse, sent: [SentRecord], since: Int64) -> ApplyOutcome {
        // A remembered epoch that differs, or a seq that went back, means the server's data was replaced.
        // Restarting before the records are laid over keeps every local value against an older backup.
        let restarting = (state.epoch != nil && state.epoch != response.epoch) || response.seq < since
        if restarting {
            restart(epoch: response.epoch)
        } else {
            let rejected = Set(response.rejected)
            for record in sent where !rejected.contains(record.key) { confirm(record) }
            for key in response.rejected { flagRejected(key) }
        }
        for todo in response.todos { take(todo) }
        for row in response.results { take(row) }
        state.lastSeq = restarting ? 0 : response.seq
        state.epoch = response.epoch
        state.clock = max(state.clock, response.clock)
        let unsent = todos.contains { $0.isQueued } || results.contains { $0.isQueued }
        return ApplyOutcome(restart: restarting, syncAgain: restarting || response.more || unsent)
    }

    /// 重新开始: lastSeq 0, every field of every record pending, no rejected marks, epoch as given.
    public mutating func restart(epoch: String?) {
        state.lastSeq = 0
        state.epoch = epoch
        for index in todos.indices {
            todos[index].pending = Set(TodoField.allCases)
            todos[index].rejected = false
        }
        for index in results.indices {
            results[index].pending = Set(ResultField.allCases)
            results[index].rejected = false
        }
    }

    /// How many records (todos and rows) carry the rejected mark.
    public var rejectedCount: Int {
        return todos.filter { $0.rejected }.count + results.filter { $0.rejected }.count
    }

    /// Step 2.2: a pending field whose stamp is still the one sent is on the server now; one changed
    /// while the request was out stays pending.
    private mutating func confirm(_ record: SentRecord) {
        if record.key.day == nil {
            guard let index = todos.firstIndex(where: { $0.id == record.key.todoId }) else { return }
            let todo = todos[index]
            todos[index].pending = todo.pending.filter { record.stamps[$0.rawValue] != (todo.stamps[$0] ?? 0) }
        } else {
            guard let index = results.firstIndex(where: { $0.key == record.key }) else { return }
            let row = results[index]
            results[index].pending = row.pending.filter { record.stamps[$0.rawValue] != (row.stamps[$0] ?? 0) }
        }
    }

    /// Step 2.3: the record is not sent again until it changes here; its pending fields stay.
    private mutating func flagRejected(_ key: RecordKey) {
        if key.day == nil {
            guard let index = todos.firstIndex(where: { $0.id == key.todoId }) else { return }
            todos[index].rejected = true
        } else {
            guard let index = results.firstIndex(where: { $0.key == key }) else { return }
            results[index].rejected = true
        }
    }

    /// Step 2.4: a todo new here is stored as it came; for a known one, the fields pending here keep their
    /// value and stamp and every other field (createdAt too) takes the server's. Stamps are not compared.
    private mutating func take(_ incoming: Todo) {
        guard let index = todos.firstIndex(where: { $0.id == incoming.id }) else {
            var added = incoming
            added.pending = []
            added.rejected = false
            todos.append(added)
            return
        }
        let local = todos[index]
        var merged = incoming
        merged.pending = local.pending
        merged.rejected = local.rejected
        for field in local.pending { merged.copy(field, from: local) }
        todos[index] = merged
    }

    /// Step 2.4 for a result row, matched by (todoId, day).
    private mutating func take(_ incoming: DayResult) {
        guard let index = results.firstIndex(where: { $0.key == incoming.key }) else {
            var added = incoming
            added.pending = []
            added.rejected = false
            results.append(added)
            return
        }
        let local = results[index]
        var merged = incoming
        merged.pending = local.pending
        merged.rejected = local.rejected
        for field in local.pending { merged.copy(field, from: local) }
        results[index] = merged
    }
}

extension Todo {
    /// Has pending fields and no rejected mark: it goes out with a coming batch (5.9).
    var isQueued: Bool { !pending.isEmpty && !rejected }

    /// Takes one field's value and stamp from `other`.
    fileprivate mutating func copy(_ field: TodoField, from other: Todo) {
        switch field {
        case .title: title = other.title
        case .isDaily: isDaily = other.isDaily
        case .remindAt: remindAt = other.remindAt
        case .dueAt: dueAt = other.dueAt
        case .completedAt: completedAt = other.completedAt
        case .urgency: urgency = other.urgency
        case .importance: importance = other.importance
        case .position: position = other.position
        case .deletedAt: deletedAt = other.deletedAt
        }
        stamps[field] = other.stamps[field] ?? 0
    }
}

extension DayResult {
    /// Has pending fields and no rejected mark: it goes out with a coming batch (5.9).
    var isQueued: Bool { !pending.isEmpty && !rejected }

    /// Takes one field's value and stamp from `other`.
    fileprivate mutating func copy(_ field: ResultField, from other: DayResult) {
        switch field {
        case .title: title = other.title
        case .isDaily: isDaily = other.isDaily
        case .urgency: urgency = other.urgency
        case .importance: importance = other.importance
        case .remindAt: remindAt = other.remindAt
        case .dueAt: dueAt = other.dueAt
        case .completedAt: completedAt = other.completedAt
        }
        stamps[field] = other.stamps[field] ?? 0
    }
}

/// Every field's stamp under its wire name, a missing one as 0.
private func stampsByName<Field>(_ stamps: [Field: Int64]) -> [String: Int64]
where Field: CaseIterable & RawRepresentable & Hashable, Field.RawValue == String {
    var named: [String: Int64] = [:]
    for field in Field.allCases { named[field.rawValue] = stamps[field] ?? 0 }
    return named
}
