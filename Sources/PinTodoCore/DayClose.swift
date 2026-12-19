import Foundation

/// Closing finished days (5.7).
extension Board {
    /// 5.7 day close: closes every day after state.lastClosedDay up to yesterday.
    /// Returns true when results or lastClosedDay changed.
    @discardableResult
    public mutating func closeDays(at now: Date, calendar: Calendar) -> Bool {
        let yesterday = WireTime.day(Stamp.day(now, calendar), plus: -1, calendar: calendar)
        guard let yesterday else { return false }
        guard let last = state.lastClosedDay else {
            state.lastClosedDay = yesterday
            return true
        }
        guard last < yesterday else { return false }

        var day = last
        while day < yesterday {
            guard let closing = WireTime.day(day, plus: 1, calendar: calendar),
                  let after = WireTime.day(closing, plus: 1, calendar: calendar),
                  let nextMidnight = WireTime.start(ofDay: after, calendar: calendar) else { break }
            day = closing
            let limit = Int64((nextMidnight.timeIntervalSince1970 * 1000).rounded())
            for todo in todos where todo.isDaily
                && todo.createdAt < nextMidnight
                && (todo.deletedAt.map { $0 >= nextMidnight } ?? true)
                && (todo.stamps[.isDaily] ?? 0) < limit
                && !results.contains(where: { $0.todoId == todo.id && $0.day == closing }) {
                var row = Board.snapshot(of: todo, day: closing, completedAt: nil, stamp: 0, calendar: calendar)
                if let completed = todo.completedAt, Stamp.day(completed, calendar) == closing {
                    row.completedAt = completed
                    row.stamps[.completedAt] = todo.stamps[.completedAt] ?? 0
                }
                results.append(row)
            }
        }
        state.lastClosedDay = yesterday
        return true
    }
}
