import PinTodoCore
import SwiftUI

/// The panel's content: undone todos, then done ones, then the field for adding.
struct TodoListView: View {
    @ObservedObject var model: AppModel
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach(model.list.undone) { todo in
                    TodoRow(todo: todo, model: model)
                }
                .onMove { source, destination in
                    model.change { $0.moveUndone(from: source, to: destination) }
                }
                ForEach(model.list.done) { todo in
                    TodoRow(todo: todo, model: model)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)

            TextField("添加待办…", text: $draft)
                .textFieldStyle(.plain)
                .padding(10)
                .onSubmit {
                    model.change { $0.add(draft) }
                    draft = ""
                }
        }
    }
}
