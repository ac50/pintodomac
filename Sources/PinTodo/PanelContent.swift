import AppKit
import PinTodoCore
import SwiftUI

/// The panel's root view: a slim handle to move the panel by, the two tabs, then the page chosen.
/// While the panel is collapsed to its edge strip, a plain colour covers them all.
struct PanelContent: View {
    @ObservedObject var model: AppModel
    /// The text in the add field. Kept here because its page goes away when the other one is shown.
    @State private var addDraft = ""
    /// The text in the filter field of the 已完成 page, kept here for the same reason.
    @State private var historyFilter = ""

    var body: some View {
        ZStack {
            // The page stays in the tree while collapsed, so a half-typed title and the
            // scroll position survive. Its minimum size keeps the strip from squeezing it.
            VStack(spacing: 0) {
                DragHandle()
                    .frame(height: 10)
                    .overlay {
                        Capsule().fill(.tertiary).frame(width: 28, height: 4).allowsHitTesting(false)
                    }
                PageTabs(model: model)
                switch model.page {
                case .undone: TodoListView(model: model, draft: $addDraft)
                case .done: DonePage(model: model, filter: $historyFilter)
                }
            }
            .frame(minWidth: 200, minHeight: 160)
            .opacity(model.collapsed ? 0 : 1)
            .allowsHitTesting(!model.collapsed)

            if model.collapsed {
                stripColor
            }
        }
        .modifier(FirstClicks())
    }

    /// Grey while nothing needs attention, otherwise the colour of the most urgent todo.
    private var stripColor: Color {
        let attention = model.board.attention(at: model.now, calendar: model.calendar)
        return attention == .normal ? .gray : attention.color
    }
}

/// A second safeguard, from macOS 15 on, for the click that makes the panel key to act as well.
/// TodoPanel.sendEvent is what makes it act, on every system.
private struct FirstClicks: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.allowsWindowActivationEvents(true)
        } else {
            content
        }
    }
}

/// The only place the panel can be moved by; the window has no title bar.
struct DragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { HandleView() }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// The view behind the handle: pressing it drags the window. TodoPanel tells a press on it from other clicks.
final class HandleView: NSView {
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }

    /// The panel is rarely the key window, and the first press has to move it all the same.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
