import CoreGraphics

/// Choosing a screen for the panel and keeping an undocked panel on one, after the screens change.
/// Rectangles are in AppKit screen coordinates.
public enum ScreenFit {
    /// The smallest part of an undocked panel that has to lie on a screen for it to stay put.
    public static let minimumVisible = CGSize(width: 40, height: 40)

    /// The index of the area that shares the most surface with `frame`; the first area when
    /// none does; nil when there are no areas.
    public static func home(of frame: CGRect, among areas: [CGRect]) -> Int? {
        guard !areas.isEmpty else { return nil }
        var best = 0
        var bestSurface: CGFloat = 0
        for (index, area) in areas.enumerated() {
            let shared = frame.intersection(area)
            let surface = shared.isNull ? 0 : shared.width * shared.height
            if surface > bestSurface {
                best = index
                bestSurface = surface
            }
        }
        return best
    }

    /// `frame` when at least `minimumVisible` of it lies on one of `areas`; otherwise moved
    /// inside its home area, keeping its size where it fits and shrunk where it does not.
    /// `frame` itself when there are no areas.
    public static func undocked(_ frame: CGRect, among areas: [CGRect]) -> CGRect {
        guard let index = home(of: frame, among: areas) else { return frame }
        let onScreen = areas.contains { area in
            let shared = frame.intersection(area)
            return !shared.isNull && shared.width >= minimumVisible.width && shared.height >= minimumVisible.height
        }
        if onScreen { return frame }
        let area = areas[index]
        let width = min(frame.width, area.width)
        let height = min(frame.height, area.height)
        return CGRect(x: min(max(frame.minX, area.minX), area.maxX - width),
                      y: min(max(frame.minY, area.minY), area.maxY - height),
                      width: width, height: height)
    }
}
