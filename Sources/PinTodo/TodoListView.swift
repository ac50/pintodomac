import PinTodoCore
import SwiftUI

/// The 未完成 page: undone todos, then the field for adding.
struct TodoListView: View {
    @ObservedObject var model: AppModel
    /// The text in the add field.
    @Binding var draft: String
    @FocusState private var addFocused: Bool
    /// The todo whose settings are open, if any.
    @State private var settingsFor: UUID? = nil

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                List {
                    ForEach(model.undone) { todo in
                        TodoRow(todo: todo, model: model, showsSettings: showsSettings(of: todo.id))
                    }
                    .onMove { source, destination in
                        let undone = model.undone
                        if let index = source.first, undone.indices.contains(index) {
                            model.moveUndone(undone[index].id, to: destination)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                // Also runs when the list is new, which onChange does not.
                .task(id: model.settingsRequest) {
                    if let id = model.settingsRequest { await openSettings(id, proxy) }
                }
                // A row that goes away may not say that its popover closed, and the settings
                // would open by themselves when the todo comes back.
                .onChange(of: model.undone.map(\.id)) { _, ids in
                    if let id = settingsFor, !ids.contains(id) { settingsFor = nil }
                }
                .onChange(of: model.settingsCloseTick) { settingsFor = nil }
            }

            TextField("添加待办…", text: $draft)
                .textFieldStyle(.plain)
                .focused($addFocused)
                .padding(10)
                .onChange(of: model.addFieldFocusTick) { addFocused = true }
                .onSubmit {
                    model.add(draft)
                    draft = ""
                }
        }
    }

    /// Whether the settings of `id` are the open ones. When they change from one todo to another,
    /// the first popover says late that it closed, and that must not close the second.
    private func showsSettings(of id: UUID) -> Binding<Bool> {
        Binding(
            get: { settingsFor == id },
            set: { shown in
                if shown {
                    settingsFor = id
                } else if settingsFor == id {
                    settingsFor = nil
                }
            }
        )
    }

    /// Scrolls to a todo that was just added and opens its settings. In this order: a popover on a row
    /// out of sight does not open, and nothing says so. Once it is open the request is cleared,
    /// which cancels this.
    @MainActor
    private func openSettings(_ id: UUID, _ proxy: ScrollViewProxy) async {
        // The list may be as new as the request.
        try? await Task.sleep(for: .milliseconds(50))
        if Task.isCancelled { return }
        proxy.scrollTo(id)
        try? await Task.sleep(for: .milliseconds(150))
        if Task.isCancelled { return }
        guard !model.collapsed, model.undone.contains(where: { $0.id == id }) else {
            model.dropSettingsRequest()
            return
        }
        settingsFor = id
        try? await Task.sleep(for: .milliseconds(500))
        if Task.isCancelled { return }
        // The popover did not open. Given up, so that it does not open by itself later.
        if settingsFor == id { settingsFor = nil }
        model.dropSettingsRequest()
    }
}
