import AppKit
import Combine
import PinTodoCore
import SwiftUI

/// The window that shows the list: no title bar, on every Space, and floating when pinned.
/// Docked to a screen edge it always floats, collapses to a thin strip, and opens while
/// the pointer is on it.
final class TodoPanel: NSPanel {
    /// The name the frame is saved under. Autosave used the same one, so a frame
    /// it saved is still restored.
    private static let frameName = "PinTodoPanel"

    private let model: AppModel
    /// The material behind the list. Its mask gives the window its shape and its shadow.
    private let background: NSVisualEffectView
    private var subscriptions: Set<AnyCancellable> = []

    /// Whether edge docking is on. The panel keeps its own copy, because a `@Published`
    /// property still holds its old value while its subscribers run.
    private var docked = false
    /// Where the panel sat when it last collapsed.
    private var dock: EdgeDock?
    /// Decides when the open docked panel collapses again.
    private var stay = EdgeStay(armed: true)
    private var lastKeyDown = Date.distantPast
    /// Looks at the pointer while the docked panel is open.
    private var watch: Timer?

    init(model: AppModel) {
        let frame = NSRect(x: 0, y: 0, width: 260, height: 320)
        self.model = model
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
        // Reports the pointer coming onto the panel; while collapsed, that is the strip.
        background.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil))

        // The order below matters. Each of the model's values arrives once on subscribing,
        // so with docking on at launch the panel is already a strip when it is first shown.
        if !setFrameUsingName(Self.frameName) { center() }
        Publishers.CombineLatest(model.$pinned, model.$edgeDocked)
            .sink { [weak self] pinned, docked in self?.level = (pinned || docked) ? .floating : .normal }
            .store(in: &subscriptions)
        model.$edgeDocked
            .sink { [weak self] on in self?.setDocked(on) }
            .store(in: &subscriptions)
        // Fires on every assignment, so setting it to true again brings the panel back to the front.
        model.$panelVisible
            .sink { [weak self] visible in self?.setShown(visible) }
            .store(in: &subscriptions)
        model.alerts
            .sink { [weak self] in self?.alert() }
            .store(in: &subscriptions)
        for name in [NSWindow.didMoveNotification, NSWindow.didEndLiveResizeNotification] {
            NotificationCenter.default.publisher(for: name, object: self)
                .sink { [weak self] _ in
                    // While docked, collapsing is what saves the frame: the strip's must never be saved.
                    guard let self, !self.docked else { return }
                    self.saveFrame(usingName: Self.frameName)
                }
                .store(in: &subscriptions)
        }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.refit() }
            .store(in: &subscriptions)
    }

    /// A window without a title bar refuses the keyboard unless this says otherwise.
    override var canBecomeKey: Bool { true }

    /// A fixed, short time. The default grows with the distance and drags on across screens.
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.15 }

    /// Notes the last key press: typing keeps the docked panel open.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown { lastKeyDown = Date() }
        super.sendEvent(event)
    }

    /// The pointer came onto the panel: a collapsed one opens.
    override func mouseEntered(with event: NSEvent) {
        if docked { open(armed: true) }
    }

    // MARK: Showing

    /// Shows or hides the panel. A docked panel comes back as its strip.
    private func setShown(_ visible: Bool) {
        if visible {
            if docked && !isVisible { collapse(animated: false) }
            orderFrontRegardless()
        } else {
            orderOut(nil)
        }
    }

    /// A reminder or a deadline came due. Showing comes first: a hidden docked panel
    /// comes back as its strip, and only then can it open.
    private func alert() {
        model.panelVisible = true
        open(armed: false)
        // Already open: open() did nothing, so it waits for the pointer here too.
        if docked { stay = EdgeStay(armed: false) }
        NSSound(named: "Glass")?.play()
    }

    // MARK: Docking

    /// Follows the menu switch. Switched off, the panel stays where it is, open.
    private func setDocked(_ on: Bool) {
        if on {
            docked = true
            collapse(animated: isVisible)
        } else if docked {
            // Moves only while the panel is still collapsed.
            open(armed: true)
            docked = false
            watch?.invalidate()
            watch = nil
            saveFrame(usingName: Self.frameName)
        }
    }

    private func collapse(animated: Bool) {
        guard docked, !model.collapsed, let area = home?.visibleFrame else { return }
        let dock = EdgeDock(panel: frame, in: area)
        self.dock = dock
        watch?.invalidate()
        watch = nil
        // To the edge first, at full size: this is the frame worth remembering.
        setFrame(dock.panel, display: true, animate: animated)
        saveFrame(usingName: Self.frameName)
        model.collapsed = true
        minSize = EdgeDock.stripSize
        maxSize = EdgeDock.stripSize
        background.maskImage = Self.mask(radius: 3)
        setFrame(dock.strip, display: true, animate: animated)
        invalidateShadow()
        // A click on a tick made the panel key; give the keyboard back to the app in use.
        if isKeyWindow {
            orderOut(nil)
            orderFrontRegardless()
        }
    }

    private func open(armed: Bool) {
        guard model.collapsed, let dock else { return }
        stay = EdgeStay(armed: armed)
        model.collapsed = false
        maxSize = NSSize(width: CGFloat(Float.greatestFiniteMagnitude), height: CGFloat(Float.greatestFiniteMagnitude))
        minSize = NSSize(width: 200, height: 160)
        background.maskImage = Self.mask(radius: 10)
        setFrame(dock.panel, display: true, animate: isVisible)
        invalidateShadow()
        watch = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.look() }
    }

    /// Runs while the docked panel is open.
    private func look() {
        let inside = frame.contains(NSEvent.mouseLocation)
        if stay.shouldClose(inside: inside, busy: isBusy, at: Date()) { collapse(animated: true) }
    }

    /// Dragging or resizing, the settings popover, a title being typed, or a key pressed
    /// within the last three seconds.
    private var isBusy: Bool {
        NSEvent.pressedMouseButtons != 0
            || !(childWindows ?? []).isEmpty
            || (isKeyWindow && (isEditingText || Date().timeIntervalSince(lastKeyDown) < 3))
    }

    /// A title is half typed, or being composed in an input method, in one of the panel's fields.
    private var isEditingText: Bool {
        guard let editor = firstResponder as? NSTextView else { return false }
        return !editor.string.isEmpty || editor.hasMarkedText()
    }

    /// The screens changed under the strip: puts it on an edge that is still there.
    private func refit() {
        guard docked, model.collapsed, let panel = dock?.panel,
              let area = home?.visibleFrame else { return }
        let moved = EdgeDock(panel: panel, in: area)
        dock = moved
        setFrame(moved.strip, display: true)
    }

    /// The screen most of the panel is on, worked out from its frame: `screen` may be nil
    /// while the window has not been shown yet or is hidden.
    private var home: NSScreen? {
        func overlap(_ screen: NSScreen) -> CGFloat {
            let shared = screen.frame.intersection(frame)
            return shared.isNull ? 0 : shared.width * shared.height
        }
        return NSScreen.screens.max { overlap($0) < overlap($1) } ?? NSScreen.main
    }

    // MARK: Shape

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
