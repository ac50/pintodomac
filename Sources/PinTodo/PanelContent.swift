import AppKit
import PinTodoCore
import SwiftUI

/// The panel's root view: a slim handle to move the panel by, then the list.
/// While the panel is collapsed to its edge strip, a plain colour covers both.
struct PanelContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            // The list stays in the tree while collapsed, so a half-typed title and the
            // scroll position survive. Its minimum size keeps the strip from squeezing it.
            VStack(spacing: 0) {
                DragHandle()
                    .frame(height: 10)
                    .overlay {
                        Capsule().fill(.tertiary).frame(width: 28, height: 4).allowsHitTesting(false)
                    }
                TodoListView(model: model)
            }
            .frame(minWidth: 200, minHeight: 160)
            .opacity(model.collapsed ? 0 : 1)
            .allowsHitTesting(!model.collapsed)

            if model.collapsed {
                stripColor
            }
        }
    }

    /// Grey while nothing needs attention, otherwise the colour of the most urgent todo.
    private var stripColor: Color {
        let attention = model.board.attention(at: model.now, calendar: model.calendar)
        return attention == .normal ? .gray : attention.color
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
