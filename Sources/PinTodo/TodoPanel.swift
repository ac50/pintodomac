import AppKit
import Combine
import SwiftUI

/// The window that shows the list: no title bar, on every Space, and floating when pinned.
final class TodoPanel: NSPanel {
    /// The name the frame is saved under. Autosave used the same one, so a frame
    /// it saved is still restored.
    private static let frameName = "PinTodoPanel"

    /// The material behind the list. Its mask gives the window its shape and its shadow.
    private let background: NSVisualEffectView
    private var subscriptions: Set<AnyCancellable> = []

    init(model: AppModel) {
        let frame = NSRect(x: 0, y: 0, width: 260, height: 320)
        background = NSVisualEffectView(frame: frame)
        // Non-activating, so typing in the panel does not pull the user out of the app they are in.
        super.init(contentRect: frame,
                   styleMask: [.resizable, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // The handle at the top is the only place to move the panel by.
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        minSize = NSSize(width: 200, height: 160)

        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.mask(radius: 10)
        let content = NSHostingView(rootView: PanelContent(model: model))
        content.sizingOptions = []
        content.frame = frame
        content.autoresizingMask = [.width, .height]
        background.addSubview(content)
        contentView = background

        if !setFrameUsingName(Self.frameName) { center() }
        for name in [NSWindow.didMoveNotification, NSWindow.didEndLiveResizeNotification] {
            NotificationCenter.default.publisher(for: name, object: self)
                .sink { [weak self] _ in self?.saveFrame(usingName: Self.frameName) }
                .store(in: &subscriptions)
        }

        model.$pinned
            .sink { [weak self] pinned in self?.level = pinned ? .floating : .normal }
            .store(in: &subscriptions)
        // Fires on every assignment, so setting it to true again brings the panel back to the front.
        model.$panelVisible
            .sink { [weak self] visible in
                if visible { self?.orderFrontRegardless() } else { self?.orderOut(nil) }
            }
            .store(in: &subscriptions)
        model.alerts
            .sink { [weak model] in
                model?.panelVisible = true
                NSSound(named: "Glass")?.play()
            }
            .store(in: &subscriptions)
    }

    /// A window without a title bar refuses the keyboard unless this says otherwise.
    override var canBecomeKey: Bool { true }

    /// A black rounded rectangle that stretches to any size while its corners keep their radius.
    private static func mask(radius: CGFloat) -> NSImage {
        let side = 2 * radius + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
