import AppKit
import SwiftUI

/// The panel's root view: a slim handle to move the panel by, then the list.
struct PanelContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            DragHandle()
                .frame(height: 10)
                .overlay {
                    Capsule().fill(.tertiary).frame(width: 28, height: 4).allowsHitTesting(false)
                }
            TodoListView(model: model)
        }
    }
}

/// The only place the panel can be moved by; the window has no title bar.
struct DragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { HandleView() }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// The view behind the handle: pressing it drags the window.
private final class HandleView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    /// The panel is rarely the key window, and the first press has to move it all the same.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
