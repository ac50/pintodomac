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
public struct EdgeStay {
    /// How long the pointer stays outside before the panel collapses.
    public static let delay: TimeInterval = 0.5

    /// Whether the pointer may close the panel by leaving it.
    private var armed: Bool
    /// When the pointer was first seen outside since it was last inside or the panel was busy.
    private var outsideSince: Date?

    /// `armed` is false when the panel opened on its own, for an alert; it then waits for the pointer to come in.
    public init(armed: Bool) {
        self.armed = armed
    }

    /// Feeds in one check of the pointer and whether something keeps the panel open; true when it should collapse now.
    public mutating func shouldClose(inside: Bool, busy: Bool, at now: Date) -> Bool {
        if inside {
            armed = true
            outsideSince = nil
            return false
        }
        guard armed else { return false }
        if busy {
            outsideSince = nil
            return false
        }
        guard let since = outsideSince else {
            outsideSince = now
            return false
        }
        return now.timeIntervalSince(since) >= Self.delay
    }
}
