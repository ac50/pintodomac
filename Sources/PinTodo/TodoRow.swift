import PinTodoCore
import SwiftUI

/// One line of the list.
struct TodoRow: View {
    let todo: Todo
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            Button {
                model.change { $0.toggle(todo.id, at: Date()) }
            } label: {
                Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle")
            }
            .buttonStyle(.plain)

            Text(todo.title)
                .strikethrough(todo.isDone)
                .lineLimit(2)
            Spacer(minLength: 4)
        }
        .contextMenu {
            Button("删除", role: .destructive) {
                model.change { $0.remove(todo.id) }
            }
        }
    }
}
