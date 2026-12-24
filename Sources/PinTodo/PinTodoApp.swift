import AppKit
import PinTodoCore
import ServiceManagement
import SwiftUI

@main
struct PinTodoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            Toggle("显示面板", isOn: $model.panelVisible)
            Toggle("置顶", isOn: $model.pinned)
            Toggle("贴边收起", isOn: $model.edgeDocked)
            Toggle("添加后打开设置", isOn: $model.openSettingsAfterAdd)
            // As a submenu, with the choice ticked.
            Picker("定时展开", selection: $model.timedOpen) {
                ForEach(TimedOpen.choices, id: \.self) { minutes in
                    Text(TimedOpen.label(minutes)).tag(minutes)
                }
            }
            .pickerStyle(.menu)
            Toggle("开机自启", isOn: launchAtLogin)
            Divider()
            Button("同步…") { delegate.showSync() }
            Button("打开数据文件夹") { model.openDataFolder() }
            Button("退出") { NSApp.terminate(nil) }
        } label: {
            let count = model.undone.count
            if count > 0 {
                Label("\(count)", systemImage: "checklist").labelStyle(.titleAndIcon)
            } else {
                Image(systemName: "checklist")
            }
        }
    }

    /// Reads the real state from the system, so a failed registration leaves the item unticked.
    private var launchAtLogin: Binding<Bool> {
        Binding(
            get: { SMAppService.mainApp.status == .enabled },
            set: { enabled in
                do {
                    if enabled {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                } catch {
                    NSLog("PinTodo: %@", String(describing: error))
                }
                model.objectWillChange.send()
            }
        )
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: TodoPanel?
    private var syncWindow: SyncWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = TodoPanel(model: .shared)
    }

    /// Creates the sync window once, then shows it.
    func showSync() {
        let window = syncWindow ?? SyncWindow(model: .shared)
        syncWindow = window
        window.present()
    }
}
