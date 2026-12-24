import Foundation

/// The fields of a result row that carry a stamp (design 5.3).
public enum ResultField: String, CaseIterable {
    case title, isDaily, urgency, importance, remindAt, dueAt, completedAt

    /// Every field at stamp 0.
    public static let zeroStamps: [ResultField: Int64] = Dictionary(uniqueKeysWithValues: allCases.map { ($0, Int64(0)) })
}

/// Names one record: a todo (day nil) or its result row for one day.
public struct RecordKey: Hashable {
    public let todoId: UUID
    public let day: String?

    public init(todoId: UUID, day: String?) {
        self.todoId = todoId
        self.day = day
    }
}

/// What one todo came to on one day (design 5.3). `title` to `importance` are a snapshot of the todo
/// when the row was written; `remindAt` and `dueAt` are the times that were in effect that day.
public struct DayResult: Equatable {
    public var todoId: UUID
    public var day: String
    public var title: String
    public var isDaily: Bool
    public var urgency: Int
    public var importance: Int
    public var remindAt: Date?
    public var dueAt: Date?
    public var completedAt: Date?
    /// When each field last changed, in milliseconds (design 5.5); always has all seven keys.
    public var stamps: [ResultField: Int64]
    /// The fields changed here that the server has not taken yet.
    public var pending: Set<ResultField>
    /// The server turned this record down; it is not sent again until it changes here (design 5.9).
    public var rejected: Bool

    public init(todoId: UUID, day: String, title: String, isDaily: Bool, urgency: Int, importance: Int,
                remindAt: Date?, dueAt: Date?, completedAt: Date?,
                stamps: [ResultField: Int64] = ResultField.zeroStamps,
                pending: Set<ResultField> = [], rejected: Bool = false) {
        self.todoId = todoId
        self.day = day
        self.title = title
        self.isDaily = isDaily
        self.urgency = urgency
        self.importance = importance
        self.remindAt = remindAt
        self.dueAt = dueAt
        self.completedAt = completedAt
        self.stamps = stamps
        self.pending = pending
        self.rejected = rejected
    }

    public var key: RecordKey { RecordKey(todoId: todoId, day: day) }
}

/// A record or a JSON text that does not follow the wire format.
public struct WireError: Error, Equatable, CustomStringConvertible {
    public let description: String
}

/// JSON in and out, and the JSON types told apart the way the server tells them apart.
public enum Wire {
    /// JSON text with sorted keys and unescaped slashes.
    public static func data(_ object: Any) throws -> Data {
        // JSONSerialization raises an Objective-C exception, not a Swift error, on what it cannot write.
        guard JSONSerialization.isValidJSONObject(object) else { throw WireError(description: "not a JSON object") }
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    /// The parsed JSON value; WireError when the bytes are not JSON.
    public static func object(_ data: Data) throws -> Any {
        do {
            return try JSONSerialization.jsonObject(with: data)
        } catch {
            throw WireError(description: "not JSON: \(error.localizedDescription)")
        }
    }

    /// A JSON true or false. JSONSerialization hands them over as CFBoolean; `as? Bool` alone would
    /// also take the numbers 0 and 1.
    static func bool(_ value: Any) -> Bool? {
        return isBoolean(value) ? value as? Bool : nil
    }

    /// A JSON number without a fraction. `as? Int` alone would also take true and 2.0.
    static func integer(_ value: Any) -> Int64? {
        // NSDecimalNumber is no CFNumber, so it is turned away before CFNumberIsFloatType sees it.
        guard !isBoolean(value), let number = value as? NSNumber, !(number is NSDecimalNumber),
              !CFNumberIsFloatType(number as CFNumber) else { return nil }
        return number.int64Value
    }

    private static func isBoolean(_ value: Any) -> Bool {
        return CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID()
    }
}

extension Todo {
    public var key: RecordKey { RecordKey(todoId: id, day: nil) }

    /// Reads a 5.2 record exactly as strictly as the server checks it (5.8). "pending" and "rejected" are optional.
    public init(wire object: Any) throws {
        let reader = try WireReader(object)
        try self.init(id: reader.id("id"), title: reader.title("title"), isDaily: reader.bool("isDaily"),
                      remindAt: reader.optionalTime("remindAt"), dueAt: reader.optionalTime("dueAt"),
                      completedAt: reader.optionalTime("completedAt"), createdAt: reader.time("createdAt"),
                      urgency: reader.level("urgency"), importance: reader.level("importance"),
                      position: reader.position("position"), deletedAt: reader.optionalTime("deletedAt"),
                      stamps: reader.stamps("stamps"), pending: reader.pending(), rejected: reader.rejected())
    }

    /// Every key, nil as NSNull, times by WireTime.format, the id uppercase. `local` adds "pending"
    /// (names sorted) and "rejected".
    public func wire(local: Bool) -> [String: Any] {
        var object: [String: Any] = [
            "id": id.uuidString,
            "createdAt": WireTime.format(createdAt),
            "title": title,
            "isDaily": isDaily,
            "remindAt": wireTime(remindAt),
            "dueAt": wireTime(dueAt),
            "completedAt": wireTime(completedAt),
            "urgency": urgency,
            "importance": importance,
            "position": position,
            "deletedAt": wireTime(deletedAt),
            "stamps": wireStamps(stamps),
        ]
        if local { addLocalKeys(&object, pending: pending, rejected: rejected) }
        return object
    }
}

extension DayResult {
    /// Reads a 5.3 record exactly as strictly as the server checks it (5.8). "pending" and "rejected" are optional.
    public init(wire object: Any) throws {
        let reader = try WireReader(object)
        try self.init(todoId: reader.id("todoId"), day: reader.day("day"), title: reader.title("title"),
                      isDaily: reader.bool("isDaily"), urgency: reader.level("urgency"),
                      importance: reader.level("importance"), remindAt: reader.optionalTime("remindAt"),
                      dueAt: reader.optionalTime("dueAt"), completedAt: reader.optionalTime("completedAt"),
                      stamps: reader.stamps("stamps"), pending: reader.pending(), rejected: reader.rejected())
    }

    /// Every key, nil as NSNull, times by WireTime.format, the id uppercase. `local` adds "pending"
    /// (names sorted) and "rejected".
    public func wire(local: Bool) -> [String: Any] {
        var object: [String: Any] = [
            "todoId": todoId.uuidString,
            "day": day,
            "title": title,
            "isDaily": isDaily,
            "urgency": urgency,
            "importance": importance,
            "remindAt": wireTime(remindAt),
            "dueAt": wireTime(dueAt),
            "completedAt": wireTime(completedAt),
            "stamps": wireStamps(stamps),
        ]
        if local { addLocalKeys(&object, pending: pending, rejected: rejected) }
        return object
    }
}

private func wireTime(_ time: Date?) -> Any {
    guard let time else { return NSNull() }
    return WireTime.format(time)
}

/// All the fields' keys, a missing stamp written as 0, so the record is never short of a key.
private func wireStamps<Field>(_ stamps: [Field: Int64]) -> [String: Any]
where Field: CaseIterable & RawRepresentable & Hashable, Field.RawValue == String {
    var object: [String: Any] = [:]
    for field in Field.allCases { object[field.rawValue] = stamps[field] ?? 0 }
    return object
}

private func addLocalKeys<Field>(_ object: inout [String: Any], pending: Set<Field>, rejected: Bool)
where Field: RawRepresentable & Hashable, Field.RawValue == String {
    object["pending"] = pending.map { $0.rawValue }.sorted()
    object["rejected"] = rejected
}

/// One record read by the rules of design 5.8: every key is there and holds its own JSON type.
/// Keys it does not ask for are ignored.
private struct WireReader {
    let object: [String: Any]

    init(_ value: Any) throws {
        guard let object = value as? [String: Any] else { throw WireError(description: "not an object") }
        self.object = object
    }

    func value(_ key: String) throws -> Any {
        guard let found = object[key] else { throw WireError(description: "missing \(key)") }
        return found
    }

    func id(_ key: String) throws -> UUID {
        guard let text = try value(key) as? String, let id = UUID(uuidString: text) else {
            throw WireError(description: "\(key) is not a UUID")
        }
        return id
    }

    /// A non-empty string, read as it is: no white space is trimmed.
    func title(_ key: String) throws -> String {
        guard let text = try value(key) as? String, !text.isEmpty else {
            throw WireError(description: "\(key) is not a non-empty string")
        }
        return text
    }

    func bool(_ key: String) throws -> Bool {
        guard let flag = try Wire.bool(value(key)) else { throw WireError(description: "\(key) is not a boolean") }
        return flag
    }

    /// 1, 2 or 3.
    func level(_ key: String) throws -> Int {
        guard let level = try Wire.integer(value(key)), (1...3).contains(level) else {
            throw WireError(description: "\(key) is not 1, 2 or 3")
        }
        return Int(level)
    }

    func position(_ key: String) throws -> String {
        guard let text = try value(key) as? String, Position.isValid(text) else {
            throw WireError(description: "\(key) is not a position key")
        }
        return text
    }

    func day(_ key: String) throws -> String {
        guard let text = try value(key) as? String, WireTime.isDay(text) else {
            throw WireError(description: "\(key) is not a day")
        }
        return text
    }

    /// A time by the reading rules of 5.4; null is not one.
    func time(_ key: String) throws -> Date {
        guard let text = try value(key) as? String, let time = WireTime.parse(text) else {
            throw WireError(description: "\(key) is not a time")
        }
        return time
    }

    /// A time, or nil for null.
    func optionalTime(_ key: String) throws -> Date? {
        if try value(key) is NSNull { return nil }
        return try time(key)
    }

    /// An object with a non-negative integer under every field's name.
    func stamps<Field>(_ key: String) throws -> [Field: Int64]
    where Field: CaseIterable & RawRepresentable & Hashable, Field.RawValue == String {
        guard let found = try value(key) as? [String: Any] else { throw WireError(description: "\(key) is not an object") }
        var stamps: [Field: Int64] = [:]
        for field in Field.allCases {
            guard let entry = found[field.rawValue] else { throw WireError(description: "missing \(key).\(field.rawValue)") }
            guard let stamp = Wire.integer(entry), stamp >= 0 else {
                throw WireError(description: "\(key).\(field.rawValue) is not a non-negative integer")
            }
            stamps[field] = stamp
        }
        return stamps
    }

    /// The local "pending" key: an array of field names; missing means none.
    func pending<Field>() throws -> Set<Field> where Field: RawRepresentable & Hashable, Field.RawValue == String {
        guard let found = object["pending"] else { return [] }
        guard let names = found as? [Any] else { throw WireError(description: "pending is not an array") }
        var fields = Set<Field>()
        for name in names {
            guard let text = name as? String, let field = Field(rawValue: text) else {
                throw WireError(description: "pending names an unknown field: \(name)")
            }
            fields.insert(field)
        }
        return fields
    }

    /// The local "rejected" key; missing means false.
    func rejected() throws -> Bool {
        guard object["rejected"] != nil else { return false }
        return try bool("rejected")
    }
}
