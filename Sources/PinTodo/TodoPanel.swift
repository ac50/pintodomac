import AppKit
import Combine
import SwiftUI

/// The window that shows the list: borderless-looking, on every Space, and floating when pinned.
final class TodoPanel: NSPanel {
    private var subscriptions: Set<AnyCancellable> = []

    init(model: AppModel) {
        let frame = NSRect(x: 0, y: 0, width: 260, height: 320)
        // Non-activating, so typing in the panel does not pull the user out of the app they are in.
        super.init(contentRect: frame,
                   styleMask: [.titled, .resizable, .fullSizeContentView, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        minSize = NSSize(width: 200, height: 160)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }

        let background = NSVisualEffectView(frame: frame)
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        let content = NSHostingView(rootView: TodoListView(model: model))
        content.sizingOptions = []
        content.frame = frame
        content.autoresizingMask = [.width, .height]
        background.addSubview(content)
        contentView = background

        center()
        setFrameAutosaveName("PinTodoPanel")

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

    override var canBecomeKey: Bool { true }
}
