import Foundation

/// Auto-placement and manual moves (5.6).
extension Board {
    /// Auto-placement (5.6). Nothing changes when the todo already sits there or is not shown.
    public mutating func place(_ id: UUID, at now: Date, calendar: Calendar) {
        guard let todo = todo(id) else { return }
        let full = order(at: now, calendar: calendar)
        guard full.contains(where: { $0.id == id }) else { return }
        let others = full.filter { $0.id != id }
        let neighbours = Board.slot(for: todo, in: others, at: now, calendar: calendar)
        relocate(id, between: neighbours.before, and: neighbours.after, full: full, others: others, at: now)
    }

    public mutating func moveBefore(_ id: UUID, target: UUID, at now: Date, calendar: Calendar) {
        let full = order(at: now, calendar: calendar)
        let others = full.filter { $0.id != id }
        guard id != target, full.contains(where: { $0.id == id }),
              let index = others.firstIndex(where: { $0.id == target }) else { return }
        relocate(id, between: index > 0 ? others[index - 1].id : nil, and: target, full: full, others: others, at: now)
    }

    public mutating func moveAfter(_ id: UUID, target: UUID, at now: Date, calendar: Calendar) {
        let full = order(at: now, calendar: calendar)
        let others = full.filter { $0.id != id }
        guard id != target, full.contains(where: { $0.id == id }),
              let index = others.firstIndex(where: { $0.id == target }) else { return }
        let next = index + 1 < others.count ? others[index + 1].id : nil
        relocate(id, between: target, and: next, full: full, others: others, at: now)
    }

    /// A drag in the undone group; `destination` is SwiftUI onMove's index into undone(at:calendar:).
    public mutating func moveUndone(_ id: UUID, to destination: Int, at now: Date, calendar: Calendar) {
        let undone = self.undone(at: now, calendar: calendar)
        if destination < undone.count {
            let target = undone[max(destination, 0)].id
            if target != id { moveBefore(id, target: target, at: now, calendar: calendar) }
        } else if let last = undone.last(where: { $0.id != id }) {
            moveAfter(id, target: last.id, at: now, calendar: calendar)
        }
    }

    /// Gives `id` a key between the two neighbours, unless it already sits between them in `full`.
    private mutating func relocate(_ id: UUID, between before: UUID?, and after: UUID?,
                                   full: [Todo], others: [Todo], at now: Date) {
        guard let index = full.firstIndex(where: { $0.id == id }) else { return }
        let previous = index > 0 ? full[index - 1].id : nil
        let next = index + 1 < full.count ? full[index + 1].id : nil
        if previous == before && next == after { return }
        let stamp = nextStamp(at: now)
        insert(id, between: before, and: after, in: others, stamp: stamp)
    }

    /// Whether `a` ranks before `b` (5.6 auto-placement, step 1): importance, urgency, earlier time
    /// today (due before remind; none last), earlier creation, then id.
    static func ranksBefore(_ a: Todo, _ b: Todo, at now: Date, calendar: Calendar) -> Bool {
        if a.importance != b.importance { return a.importance > b.importance }
        if a.urgency != b.urgency { return a.urgency > b.urgency }
        let timeA = a.occurrence(of: a.dueAt ?? a.remindAt, on: now, calendar: calendar)
        let timeB = b.occurrence(of: b.dueAt ?? b.remindAt, on: now, calendar: calendar)
        switch (timeA, timeB) {
        case let (x?, y?) where x != y: return x < y
        case (_?, nil): return true
        case (nil, _?): return false
        default: break
        }
        if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        return Position.idLess(a.id, b.id)
    }

    /// Where placement puts `todo` in `order`, the full order without it (step 2): its two neighbours.
    static func slot(for todo: Todo, in order: [Todo], at now: Date, calendar: Calendar) -> (before: UUID?, after: UUID?) {
        var index = order.count - 1
        while index >= 0 {
            if ranksBefore(order[index], todo, at: now, calendar: calendar) {
                return (order[index].id, index + 1 < order.count ? order[index + 1].id : nil)
            }
            index -= 1
        }
        return (nil, order.first?.id)
    }

    /// Gives `id` a key between its new neighbours in `order` (the full order without it), first renumbering
    /// a run of equal keys (format doc section 2). Every todo it touches gets `stamp` on position, pending.
    mutating func insert(_ id: UUID, between before: UUID?, and after: UUID?, in order: [Todo], stamp: Int64) {
        let lower = order.first { $0.id == before }
        let upper = order.first { $0.id == after }
        let key: String
        if let lower, let upper, lower.position == upper.position,
           let start = order.firstIndex(where: { $0.id == upper.id }) {
            var end = start
            while end < order.count && order[end].position == upper.position { end += 1 }
            let limit: String? = end < order.count ? order[end].position : nil
            var previous = lower.position
            for member in order[start..<end] {
                let renumbered = Position.between(previous, limit)
                setPosition(renumbered, of: member.id, stamp: stamp)
                previous = renumbered
            }
            key = Position.between(lower.position, positionOf(upper.id))
        } else {
            key = Position.between(lower?.position, upper?.position)
        }
        setPosition(key, of: id, stamp: stamp)
    }

    private func positionOf(_ id: UUID) -> String {
        return todo(id)?.position ?? ""
    }

    private mutating func setPosition(_ key: String, of id: UUID, stamp: Int64) {
        guard let index = todos.firstIndex(where: { $0.id == id }) else { return }
        todos[index].position = key
        mark(.position, of: id, stamp: stamp)
    }
}
