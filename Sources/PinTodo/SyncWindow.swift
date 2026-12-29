import AppKit
import PinTodoCore
import SwiftUI

/// The one small window behind 同步… (5.11). Not a child of the panel, so it does not keep a docked panel open.
final class SyncWindow: NSWindow {
    private var shown = false

    init(model: AppModel) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 150),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        title = "同步"
        isReleasedWhenClosed = false
        contentView = NSHostingView(rootView: SyncSettingsView(model: model))
    }

    /// Brings the app forward (it has no Dock icon and is rarely active) and shows the window.
    func present() {
        if !shown {
            center()
            shown = true
        }
        NSApp.activate()
        makeKeyAndOrderFront(nil)
    }
}

/// The server, the token, the switch and the status line. Edits stay in drafts and reach the model only on
/// Return, on the switch and when the window closes: a new address or token starts over (5.9), so not per key.
struct SyncSettingsView: View {
    @ObservedObject var model: AppModel
    @State private var server: String
    @State private var token: String

    init(model: AppModel) {
        self.model = model
        _server = State(initialValue: model.syncSettings.server)
        _token = State(initialValue: model.syncSettings.token)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("服务器", text: $server, prompt: Text("https://todo.example.com"))
                .onSubmit { commit(enabled: model.syncSettings.enabled) }
            SecureField("口令", text: $token)
                .onSubmit { commit(enabled: model.syncSettings.enabled) }
            Toggle("开启同步", isOn: Binding(
                get: { model.syncSettings.enabled },
                set: { commit(enabled: $0) }
            ))
            Text(model.syncStatus)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 340)
        .onDisappear { commit(enabled: model.syncSettings.enabled) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            commit(enabled: model.syncSettings.enabled)
        }
    }

    /// Writes the drafts and the switch to the model once, and only if something changed.
    private func commit(enabled: Bool) {
        let next = SyncSettings(enabled: enabled, server: server, token: token)
        if next != model.syncSettings { model.syncSettings = next }
        server = next.server
        token = next.token
    }
}
