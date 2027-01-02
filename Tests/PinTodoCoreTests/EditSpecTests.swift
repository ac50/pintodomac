import XCTest
import PinTodoCore

final class EditSpecTests: XCTestCase {
    /// The record's own values with the keys the case gives laid over them: a key the editor
    /// did not show is equal on both sides and so never committed.
    private func values(_ object: Any?, over todo: Todo) throws -> EditorValues {
        var values = EditorValues(todo)
        let given = object as? [String: Any] ?? [:]
        if let title = given["title"] { values.title = title as? String ?? "" }
        if let time = given["remindAt"] { values.remindAt = time is NSNull ? nil : try specTime(time) }
        if let time = given["dueAt"] { values.dueAt = time is NSNull ? nil : try specTime(time) }
        if let level = given["urgency"] as? Int { values.urgency = level }
        if let level = given["importance"] as? Int { values.importance = level }
        return values
    }

    func testEdits() {
        runCases("edits.json") { c in
            let now = try specTime(c.value("now")), calendar = try specCalendar(c.value("zone"))
            let before = try specBoard(c)
            var after = before
            let op = try c.value("op") as? [String: Any] ?? [:]
            let id = try specId(op["id"])
            switch op["type"] as? String {
            case "add":
                after.add(id, title: op["title"] as? String ?? "", urgency: op["urgency"] as? Int ?? 2,
                          importance: op["importance"] as? Int ?? 2, at: now, calendar: calendar)
            case "rename": after.rename(id, to: op["title"] as? String ?? "", at: now, calendar: calendar)
            case "commit":
                guard let todo = before.todo(id) else { throw SpecError(description: "no todo \(id)") }
                after.commit(id, opened: try values(op["opened"], over: todo), left: try values(op["left"], over: todo),
                             at: now, calendar: calendar)
            case "setDaily": after.setDaily(id, op["value"] as? Bool ?? false, at: now, calendar: calendar)
            case "delete": after.delete(id, at: now, calendar: calendar)
            case "moveBefore": after.moveBefore(id, target: try specId(op["target"]), at: now, calendar: calendar)
            case "moveAfter": after.moveAfter(id, target: try specId(op["target"]), at: now, calendar: calendar)
            case let type: throw SpecError(description: "unknown op \(type ?? "nil")")
            }
            try assertChanged(c, before: before, after: after)
        }
    }
}
