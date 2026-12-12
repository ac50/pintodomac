import PinTodoCore
import SwiftUI

/// One line of the list: tick, title, and the marks that say when it matters.
struct TodoRow: View {
    let todo: Todo
    @ObservedObject var model: AppModel
    /// The title being typed while editing in place; nil when not editing.
    @State private var draft: String? = nil
    @State private var showsSettings = false
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 6) {
            Button {
                model.change { $0.toggle(todo.id, at: Date()) }
            } label: {
                Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle")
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
                model.change { $0.remove(todo.id) }
            }
        }
        .popover(isPresented: $showsSettings) {
            TodoSettings(todo: current, calendar: model.calendar)
        }
    }

    @ViewBuilder private var title: some View {
        if draft != nil {
            TextField("", text: Binding(get: { draft ?? "" }, set: { draft = $0 }))
                .textFieldStyle(.plain)
                .focused($editing)
                .onAppear { editing = true }
                .onSubmit { commit() }
                .onExitCommand { draft = nil }
                // Clicking elsewhere keeps the edit, as renaming a file in Finder does.
                .onChange(of: editing) { _, focused in
                    if !focused { commit() }
                }
        } else {
            Text(todo.title)
                .strikethrough(todo.isDone)
                .lineLimit(2)
                .onTapGesture(count: 2) { draft = todo.title }
        }
    }

    /// Saves the edited title once: Return and losing focus can both ask for it.
    private func commit() {
        guard let text = draft else { return }
        draft = nil
        model.change { $0.rename(todo.id, to: text) }
    }

    /// The deadline if there is one, otherwise the reminder; with the date when it is not today.
    private var timeLabel: String? {
        guard let moment = todo.occurrence(of: todo.dueAt ?? todo.remindAt, on: model.now,
                                           calendar: model.calendar) else { return nil }
        let today = model.calendar.isDate(moment, inSameDayAs: model.now)
        return Stamp.string(moment, today ? "HH:mm" : "MM-dd HH:mm", model.calendar)
    }

    /// The todo as the list holds it now, so the settings never edit a stale copy.
    private var current: Binding<Todo> {
        Binding(
            get: { model.list.todos.first { $0.id == todo.id } ?? todo },
            set: { edited in model.change { $0.update(edited) } }
        )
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

/// The three optional properties of a todo.
private struct TodoSettings: View {
    @Binding var todo: Todo
    let calendar: Calendar

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("每天必做", isOn: Binding(
                get: { todo.isDaily },
                set: { todo.setDaily($0, at: Date(), calendar: calendar) }
            ))
            TimeField(title: "提醒时间", time: $todo.remindAt, showsDate: !todo.isDaily)
            TimeField(title: "最晚完成", time: $todo.dueAt, showsDate: !todo.isDaily)
        }
        .padding()
    }
}

/// A tick that turns a time on or off, and a picker for it while it is on.
private struct TimeField: View {
    let title: String
    @Binding var time: Date?
    let showsDate: Bool

    var body: some View {
        HStack {
            Toggle(title, isOn: Binding(
                get: { time != nil },
                set: { time = $0 ? Date().addingTimeInterval(3600) : nil }
            ))
            Spacer()
            if let value = time {
                DatePicker("", selection: Binding(get: { value }, set: { time = $0 }),
                           displayedComponents: showsDate ? [.date, .hourAndMinute] : [.hourAndMinute])
                    .labelsHidden()
            }
        }
    }
}
