import PinTodoCore
import SwiftUI

/// The panel's content: undone todos, then done ones, then the field for adding.
struct TodoListView: View {
    @ObservedObject var model: AppModel
    @State private var draft = ""
    @FocusState private var addFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                List {
                    ForEach(model.undone) { todo in
                        TodoRow(todo: todo, model: model)
                    }
                    .onMove { source, destination in
                        let undone = model.undone
                        if let index = source.first, undone.indices.contains(index) {
                            model.moveUndone(undone[index].id, to: destination)
                        }
                    }
                    ForEach(model.done) { todo in
                        TodoRow(todo: todo, model: model)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .onChange(of: model.settingsRequest) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id) } }
                }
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
}
