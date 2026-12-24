import CoreGraphics
import Foundation

/// Where a panel docked to the left or right screen edge sits, collapsed to a strip and open.
/// Rectangles are in AppKit screen coordinates: origin bottom-left, y grows upwards.
public struct EdgeDock: Equatable {
    public enum Side { case left, right }

    /// The size of the strip a docked panel collapses to.
    public static let stripSize = CGSize(width: 6, height: 64)

    public let side: Side
    /// The frame while collapsed.
    public let strip: CGRect
    /// The frame while open.
    public let panel: CGRect

    /// Docks `panel` to the side of `area` its centre is on, shrunk to fit and moved inside `area`.
    public init(panel: CGRect, in area: CGRect) {
        let side: Side = panel.midX < area.midX ? .left : .right
        let width = min(panel.width, area.width)
        let height = min(panel.height, area.height)
        let open = CGRect(x: side == .left ? area.minX : area.maxX - width,
                          y: min(max(panel.minY, area.minY), area.maxY - height),
                          width: width, height: height)
        let size = Self.stripSize
        self.side = side
        self.panel = open
        strip = CGRect(x: side == .left ? area.minX : area.maxX - size.width,
                       y: open.maxY - size.height,
                       width: size.width, height: size.height)
    }
}

/// Decides when a panel opened from its edge strip collapses again: once the pointer has been
/// outside it for `delay`, counted only after the pointer has been inside and while nothing is busy.
/// A panel that opened on its own may also have a limit to how long it waits for the pointer.
public struct EdgeStay {
    /// How long the pointer stays outside before the panel collapses.
    public static let delay: TimeInterval = 0.5
    /// How long the pointer has to come back after a menu closed: the item picked may lie outside the panel.
    public static let menuGrace: TimeInterval = 3

    /// Whether the pointer may close the panel by leaving it.
    private var armed: Bool
    /// When a panel that is not armed stops waiting for the pointer; nil when it waits as long as it takes.
    private var limit: Date?
    /// When the pointer was first seen outside since it was last inside or the panel was busy.
    private var outsideSince: Date?
    /// The end of the time a closed menu gives the pointer to come back; nil once it has.
    private var graceEnd: Date?

    /// `armed` is false when the panel opened on its own; it then waits for the pointer to come in,
    /// until `limit` when there is one.
    public init(armed: Bool, until limit: Date? = nil) {
        self.armed = armed
        self.limit = limit
    }

    /// A menu closed: the panel does not collapse before `menuGrace` is over. Changes nothing for a panel that
    /// opened on its own and still waits for the pointer.
    public mutating func menuClosed(at now: Date) {
        if armed { graceEnd = now + Self.menuGrace }
    }

    /// Feeds in one check of the pointer and whether something keeps the panel open; true when it should collapse now.
    public mutating func shouldClose(inside: Bool, busy: Bool, at now: Date) -> Bool {
        if inside {
            armed = true
            limit = nil
            outsideSince = nil
            graceEnd = nil
            return false
        }
        if busy {
            outsideSince = nil
            return false
        }
        guard armed else { return limit.map { now >= $0 } ?? false }
        guard let since = outsideSince else {
            outsideSince = now
            return false
        }
        return now.timeIntervalSince(since) >= Self.delay && (graceEnd.map { now >= $0 } ?? true)
    }
}
