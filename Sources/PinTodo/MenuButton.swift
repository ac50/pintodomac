import AppKit
import SwiftUI

/// A small button that opens a system menu at the pointer. Not SwiftUI's Menu: the check every minute redraws
/// the view behind that one, which may close it while it is open.
struct MenuButton: View {
    private let label: String
    /// Asked for at each click, so the ticks are up to date.
    private let items: () -> [NSMenuItem]
    /// The last menu, kept until the next one opens. A ChoiceItem is its own target, which a menu item does not
    /// retain, and nothing promises that a pick is reported before popUp returns.
    private static var lastMenu: NSMenu?

    init(_ label: String, items: @escaping () -> [NSMenuItem]) {
        self.label = label
        self.items = items
    }

    var body: some View {
        Button(action: popUp) {
            HStack(spacing: 3) {
                Text(label).lineLimit(1)
                Image(systemName: "chevron.down").imageScale(.small).accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Returns when the menu has closed.
    private func popUp() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.items = items()
        Self.lastMenu = menu
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

/// A menu item that runs a closure.
final class ChoiceItem: NSMenuItem {
    private let pick: () -> Void

    /// `on` puts a tick in front of it.
    init(_ title: String, on: Bool, pick: @escaping () -> Void) {
        self.pick = pick
        super.init(title: title, action: #selector(ChoiceItem.picked), keyEquivalent: "")
        target = self
        state = on ? .on : .off
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    @objc private func picked() {
        pick()
    }
}
