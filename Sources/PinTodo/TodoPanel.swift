import AppKit
import Combine
import PinTodoCore
import SwiftUI

/// The window that shows the two pages: no title bar, on every Space, and floating when pinned.
/// Docked to a screen edge it always floats, collapses to a thin strip, and opens while
/// the pointer is on it.
final class TodoPanel: NSPanel {
    /// The name the frame is saved under. Autosave used the same one, so a frame
    /// it saved is still restored.
    private static let frameName = "PinTodoPanel"

    private let model: AppModel
    /// The material behind the list. Its mask gives the window its shape and its shadow.
    private let background: NSVisualEffectView
    /// What the window went through, for when it goes missing.
    private let log: PanelLog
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
        log = PanelLog(directory: model.storage.directory)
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
        // The app is hardly ever the active one. Set before the panel is first shown: a later change
        // waits for the window to become active.
        allowsToolTipsWhenApplicationIsInactive = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        minSize = NSSize(width: 200, height: 160)

        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.mask(radius: 10)
        let content = PanelHostingView(rootView: PanelContent(model: model))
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
        model.timedOpens
            .sink { [weak self] in self?.openForAWhile() }
            .store(in: &subscriptions)
        // Done at once, not on a later turn: the model saves the title as soon as send() returns.
        model.typingEnds
            .sink { [weak self] in self?.endTyping() }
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
        // The item picked may lie outside the panel, and the pointer with it.
        NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)
            .sink { [weak self] _ in
                guard let self, self.docked, !self.model.collapsed else { return }
                self.stay.menuClosed(at: Date())
            }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.recover("screens-changed") }
            .store(in: &subscriptions)
        // Not said to be posted on the main thread, so handed to it, as AppModel does.
        let wakes = [
            (NSWorkspace.didWakeNotification, "wake"),
            (NSWorkspace.screensDidWakeNotification, "screens-wake"),
        ]
        for (name, event) in wakes {
            NSWorkspace.shared.notificationCenter.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.woke(event) }
                .store(in: &subscriptions)
        }
        NotificationCenter.default.publisher(for: NSWindow.didChangeOcclusionStateNotification, object: self)
            .sink { [weak self] _ in self?.record("occlusion") }
            .store(in: &subscriptions)
        record("launch")
    }

    /// A window without a title bar refuses the keyboard unless this says otherwise.
    override var canBecomeKey: Bool { true }

    /// A fixed, short time. The default grows with the distance and drags on across screens.
    override func animationResizeTime(_ newFrame: NSRect) -> TimeInterval { 0.15 }

    /// Notes the last key press: typing keeps the docked panel open. And makes a click act at once: the panel
    /// is usually not the key window, and the system would spend the first click on making it that.
    /// The app is not activated. A press on the handle takes the keyboard no more than it did.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown { lastKeyDown = Date() }
        if event.type == .leftMouseDown, !isKeyWindow, !hitsHandle(event) { makeKey() }
        super.sendEvent(event)
    }

    /// Whether a click lands on the handle the panel is moved by.
    private func hitsHandle(_ event: NSEvent) -> Bool {
        guard let content = contentView, let parent = content.superview else { return false }
        // hitTest takes a point in the coordinates of the parent.
        return content.hitTest(parent.convert(event.locationInWindow, from: nil)) is HandleView
    }

    /// The pointer came onto the panel: a collapsed one opens. An open one takes note at once: a menu opened
    /// before the next look would stop the looks, and a panel that opened on its own would not know of the visit.
    override func mouseEntered(with event: NSEvent) {
        guard docked else { return }
        if model.collapsed { open(armed: true) } else { look() }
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
        // model.panelVisible still holds its old value here.
        record(visible ? "show" : "hide")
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

    /// 定时展开: shows a collapsed panel for a while, without a sound and without taking the keyboard.
    /// A panel that is open already only comes to the front; a hidden one stays hidden.
    private func openForAWhile() {
        guard model.panelVisible else { return }
        orderFrontRegardless()
        guard docked, model.collapsed else { return }
        // Changing the page may save, and saving may raise an alert. That opens the panel until the pointer
        // comes, and open() below then does nothing.
        model.show(.undone)
        open(armed: false, until: Date() + TimedOpen.stay)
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

    /// Opens the collapsed panel; `armed` and `limit` are EdgeStay's. Does nothing when it is open.
    private func open(armed: Bool, until limit: Date? = nil) {
        guard model.collapsed, let dock else { return }
        stay = EdgeStay(armed: armed, until: limit)
        model.collapsed = false
        maxSize = NSSize(width: CGFloat(Float.greatestFiniteMagnitude), height: CGFloat(Float.greatestFiniteMagnitude))
        minSize = NSSize(width: 200, height: 160)
        background.maskImage = Self.mask(radius: 10)
        setFrame(dock.panel, display: true, animate: isVisible)
        invalidateShadow()
        // In the default mode on purpose: it stands still while a menu is open, so the panel does not
        // collapse from under it.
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

    /// Takes the text being typed as it stands, then gives up the keyboard focus.
    private func endTyping() {
        if let editor = firstResponder as? NSTextView, editor.hasMarkedText() {
            // Letters still in the input method go in the way it commits them, so the field's binding hears of them.
            let before = editor.string
            let range = editor.markedRange()
            let typed = (before as NSString).substring(with: range)
            editor.inputContext?.discardMarkedText()
            // The input method may itself commit or remove its letters during that call, and then `range` is
            // out of date: inserting there could double the letters, replace others, or reach past the end.
            if editor.string == before {
                editor.insertText(typed, replacementRange: range)
            } else if editor.string == (before as NSString).replacingCharacters(in: range, with: "") {
                editor.insertText(typed, replacementRange: NSRange(location: range.location, length: 0))
            }
            // Otherwise it has committed its own text through the field, and there is nothing to add.
        }
        if !makeFirstResponder(nil) { endEditing(for: nil) }
    }

    // MARK: Screens

    /// The Mac or only its screens woke: recovers now, and again two seconds later, as the
    /// screens may be reported late.
    private func woke(_ event: String) {
        record(event)
        recover(event)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.recover("\(event)+2s") }
    }

    /// Puts the panel on a screen that is still there and, while 显示面板 is on, back on screen.
    /// After a long sleep the strip has gone missing, and switching 显示面板 off and on, which does not
    /// move it, brought it back. Whether the system took the window down or only stopped drawing it is
    /// not known, so the collapsed strip goes through the same steps here.
    private func recover(_ reason: String) {
        record("recover-before", reason: reason)
        if docked && model.collapsed {
            refit()
        } else if docked {
            // The open panel stays open: whatever holds it open (typing, a menu, an alert) still does,
            // and the watch timer collapses it as usual. With less than 40×40 of it on any screen, it moves,
            // still open, to the edge of its home screen. No save: while docked, only collapsing saves the frame.
            if ScreenFit.undocked(frame, among: NSScreen.screens.map(\.visibleFrame)) != frame,
               let area = home?.visibleFrame {
                setFrame(EdgeDock(panel: frame, in: area).panel, display: true)
            }
        } else {
            let fitted = ScreenFit.undocked(frame, among: NSScreen.screens.map(\.visibleFrame))
            if fitted != frame {
                setFrame(fitted, display: true)
                saveFrame(usingName: Self.frameName)
            }
        }
        if model.panelVisible {
            // The same as switching 显示面板 off and on, which brought the strip back: AppKit may still
            // count it as visible, and then ordering it to the front alone changes nothing. collapse()
            // uses the same pair. Not while the panel has the keyboard, which orderOut would take away.
            if docked && model.collapsed && !isKeyWindow { orderOut(nil) }
            orderFrontRegardless()
            contentView?.needsDisplay = true
            displayIfNeeded()
        }
        record("recover-after", reason: reason)
    }

    /// The screens changed under the strip: puts it on an edge that is still there.
    private func refit() {
        guard docked, model.collapsed, let panel = dock?.panel,
              let area = home?.visibleFrame else { return }
        let moved = EdgeDock(panel: panel, in: area)
        dock = moved
        setFrame(moved.strip, display: true)
    }

    /// The screen most of the panel is on, worked out from its frame, or the first screen when it is
    /// on none: `screen` may be nil while the window has not been shown yet or is hidden.
    private var home: NSScreen? {
        let screens = NSScreen.screens
        guard let index = ScreenFit.home(of: frame, among: screens.map(\.frame)) else { return NSScreen.main }
        return screens[index]
    }

    // MARK: Log

    /// Writes one line to panel.log: `event`, the reason when there is one, then the window's state.
    private func record(_ event: String, reason: String? = nil) {
        let screens = NSScreen.screens.map { "\(Self.text($0.frame))/\(Self.text($0.visibleFrame))" }
        var details = [
            "screens=\(screens.isEmpty ? "none" : screens.joined(separator: ";"))",
            "frame=\(Self.text(frame))",
            "visible=\(isVisible)",
            "occlusionVisible=\(occlusionState.contains(.visible))",
            "onActiveSpace=\(isOnActiveSpace)",
            "level=\(level.rawValue)",
            "docked=\(docked)",
            "collapsed=\(model.collapsed)",
            "panelVisible=\(model.panelVisible)",
        ]
        if let reason { details.insert("reason=\(reason)", at: 0) }
        log.write(event, details.joined(separator: " "))
    }

    /// A rectangle as "x,y,widthxheight", without spaces.
    private static func text(_ rect: NSRect) -> String {
        String(format: "%g,%g,%gx%g", rect.minX, rect.minY, rect.width, rect.height)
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

/// Hosts the panel's content and accepts the first click, in case the panel is not yet key when
/// TodoPanel.sendEvent passes the click on.
private final class PanelHostingView: NSHostingView<PanelContent> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
