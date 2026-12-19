import PinTodoCore
import SwiftUI

/// The panel's content: undone todos, then done ones, then the field for adding.
struct TodoListView: View {
    @ObservedObject var model: AppModel
    @State private var draft = ""

    var body: some View {
        VStack(spacing: 0) {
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

            TextField("添加待办…", text: $draft)
                .textFieldStyle(.plain)
                .padding(10)
                .onSubmit {
                    model.add(draft)
                    draft = ""
                }
        }
    }
}
