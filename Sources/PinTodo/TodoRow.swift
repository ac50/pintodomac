import PinTodoCore
import SwiftUI

/// One line of the list: tick, title, and the marks that say when it matters.
struct TodoRow: View {
    let todo: Todo
    @ObservedObject var model: AppModel
    /// Whether this row's settings are open. The list holds it, as only one row's can be.
    @Binding var showsSettings: Bool
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 6) {
            Button {
                model.toggle(todo.id)
            } label: {
                Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
            }
            .buttonStyle(.plain)

            title
            Spacer(minLength: 4)
            if todo.isDaily {
                Image(systemName: "repeat").font(.caption)
            }
            if let time = timeLabel {
                Text(time).font(.caption).monospacedDigit()
            }
        }
        .foregroundStyle(todo.status(at: model.now, calendar: model.calendar).color)
        .contextMenu {
            Button("设置…") { showsSettings = true }
            Button("删除", role: .destructive) {
                model.delete(todo.id)
            }
        }
        .popover(isPresented: $showsSettings) {
            TodoSettings(model: model, id: todo.id)
                // A row scrolled out of sight may not say that its popover closed, and the settings would
                // open by themselves when it scrolls back. On the content, as the row's own onDisappear
                // could close a popover that is still showing.
                .onDisappear { showsSettings = false }
        }
    }

    private var isDone: Bool { todo.isDone(at: model.now, calendar: model.calendar) }

    @ViewBuilder private var title: some View {
        if model.titleEdit?.id == todo.id {
            TextField("", text: Binding(
                get: { model.titleEdit?.text ?? "" },
                set: { model.setTitleEdit(todo.id, $0) }
            ))
            .textFieldStyle(.plain)
            .focused($editing)
            .onAppear { editing = true }
            .onSubmit { model.commitTitleEdit(todo.id) }
            .onExitCommand { model.cancelTitleEdit() }
            // Clicking elsewhere keeps the edit, as renaming a file in Finder does.
            .onChange(of: editing) { _, focused in
                if !focused { model.commitTitleEdit(todo.id) }
            }
            // So does the row going away, or scrolling out of sight.
            .onDisappear { model.commitTitleEdit(todo.id) }
        } else {
            Text(todo.title)
                .strikethrough(isDone)
                .lineLimit(2)
                .onTapGesture(count: 2) { model.beginTitleEdit(todo) }
        }
    }

    /// The deadline if there is one, otherwise the reminder; with the date when it is not today.
    private var timeLabel: String? {
        guard let moment = todo.occurrence(of: todo.dueAt ?? todo.remindAt, on: model.now,
                                           calendar: model.calendar) else { return nil }
        let today = model.calendar.isDate(moment, inSameDayAs: model.now)
        return Stamp.string(moment, today ? "HH:mm" : "MM-dd HH:mm", model.calendar)
    }
}

extension TodoStatus {
    /// The colour a status is shown in: on a row, and on the strip of a docked panel.
    var color: Color {
        switch self {
        case .normal: return .primary
        case .reminding: return .orange
        case .overdue: return .red
        case .done: return .secondary
        }
    }
}
