import AppKit
import SwiftUI

@main
struct PinTodoApp: App {
    var body: some Scene {
        MenuBarExtra("PinTodo", systemImage: "checklist") {
            Button("退出") { NSApp.terminate(nil) }
        }
    }
}
