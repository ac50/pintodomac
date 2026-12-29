import Foundation
import XCTest
import PinTodoCore

final class SyncSpecTests: XCTestCase {
    func testOverlay() {
        runCases("overlay.json") { c in
            let op = try c.value("op") as? [String: Any] ?? [:]
            guard op["type"] as? String == "applyResponse" else {
                throw SpecError(description: "unknown op \(op["type"] ?? "nil")")
            }
            let state = op["state"] as? [String: Any] ?? [:]
            var before = try specBoard(c)
            before.state.lastSeq = try integer(state["lastSeq"])
            before.state.epoch = try optionalString(state["epoch"])
            let sent = try (op["sent"] as? [Any] ?? []).map { try sentRecord($0) }
            let response = try SyncResponse(wire: op["response"] ?? NSNull())

            var after = before
            let outcome = after.apply(response, sent: sent, since: try integer(op["since"]))

            try assertChanged(c, before: before, after: after)
            let expect = try c.value("expect") as? [String: Any] ?? [:]
            let expectedState = expect["state"] as? [String: Any] ?? [:]
            XCTAssertEqual(after.state.lastSeq, try integer(expectedState["lastSeq"]), "\(c.label): lastSeq")
            XCTAssertEqual(after.state.epoch, try optionalString(expectedState["epoch"]), "\(c.label): epoch")
            XCTAssertEqual(outcome.restart, expect["restart"] as? Bool, "\(c.label): restart")
            XCTAssertEqual(outcome.syncAgain, expect["syncAgain"] as? Bool, "\(c.label): syncAgain")
        }
    }

    /// Format doc 3.5, the client's side: the request is written back in shape, the response is read.
    func testExchanges() {
        runCases("exchanges.json") { c in
            guard let status = try c.value("status") as? Int else { throw SpecError(description: "status is not an integer") }
            // The requests of refused exchanges are broken on purpose and come without a response.
            guard status == 200 else { return }
            guard let request = try c.value("request") as? [String: Any],
                  let response = try c.value("response") as? [String: Any] else {
                throw SpecError(description: "request or response is not an object")
            }

            let rawTodos = request["todos"] as? [Any] ?? []
            let rawResults = request["results"] as? [Any] ?? []
            let todos = rawTodos.compactMap { try? Todo(wire: $0) }
            let results = rawResults.compactMap { try? DayResult(wire: $0) }
            if todos.count == rawTodos.count && results.count == rawResults.count {
                guard let deviceId = request["deviceId"] as? String else { throw SpecError(description: "deviceId is not a string") }
                let built = SyncRequest(deviceId: deviceId, since: try integer(request["since"]), todos: todos, results: results)
                var expected = request
                expected["todos"] = todos.map { $0.wire(local: false) }
                expected["results"] = results.map { $0.wire(local: false) }
                XCTAssertEqual(try Wire.data(built.wire()), try Wire.data(expected), "\(c.label): request")
            } else {
                XCTAssertFalse((response["rejected"] as? [Any] ?? []).isEmpty, "\(c.label): an unreadable record is not rejected")
            }

            let read = try SyncResponse(wire: response)
            XCTAssertEqual(read.epoch, response["epoch"] as? String, "\(c.label): epoch")
            XCTAssertEqual(read.seq, try integer(response["seq"]), "\(c.label): seq")
            XCTAssertEqual(read.more, response["more"] as? Bool, "\(c.label): more")
            XCTAssertEqual(read.clock, try integer(response["clock"]), "\(c.label): clock")
            XCTAssertEqual(read.todos.count, (response["todos"] as? [Any])?.count, "\(c.label): todos")
            XCTAssertEqual(read.results.count, (response["results"] as? [Any])?.count, "\(c.label): results")
            let kept = (response["rejected"] as? [Any] ?? []).filter { namesARecord($0) }
            XCTAssertEqual(read.rejected.count, kept.count, "\(c.label): rejected")
        }
    }

    // MARK: Reading the cases

    private func integer(_ value: Any?) throws -> Int64 {
        guard let number = value as? NSNumber else { throw SpecError(description: "not an integer: \(String(describing: value))") }
        return number.int64Value
    }

    /// A string, or nil for null; anything else (a missing key too) throws.
    private func optionalString(_ value: Any?) throws -> String? {
        guard let value else { throw SpecError(description: "missing string") }
        if value is NSNull { return nil }
        guard let text = value as? String else { throw SpecError(description: "not a string: \(value)") }
        return text
    }

    /// One entry of op.sent: the record it names and its stamps as they are written.
    private func sentRecord(_ value: Any) throws -> SentRecord {
        guard let object = value as? [String: Any], let stamps = object["stamps"] as? [String: Any] else {
            throw SpecError(description: "sent entry is not an object with stamps: \(value)")
        }
        let key: RecordKey
        switch object["kind"] as? String {
        case "todo": key = RecordKey(todoId: try specId(object["id"]), day: nil)
        case "result":
            guard let day = object["day"] as? String else { throw SpecError(description: "sent result has no day") }
            key = RecordKey(todoId: try specId(object["todoId"]), day: day)
        case let kind: throw SpecError(description: "unknown sent kind \(kind ?? "nil")")
        }
        return SentRecord(key: key, stamps: try stamps.mapValues { try integer($0) })
    }

    /// Step 3's lenient rule for a "rejected" entry: a todo with a UUID id, or a result with a UUID todoId
    /// and a string day.
    private func namesARecord(_ entry: Any) -> Bool {
        guard let object = entry as? [String: Any] else { return false }
        switch object["kind"] as? String {
        case "todo": return (object["id"] as? String).flatMap { UUID(uuidString: $0) } != nil
        case "result":
            return (object["todoId"] as? String).flatMap { UUID(uuidString: $0) } != nil && object["day"] is String
        default: return false
        }
    }
}
