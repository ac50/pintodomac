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
        }
    }

    private var isDone: Bool { todo.isDone(at: model.now, calendar: model.calendar) }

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
                .strikethrough(isDone)
                .lineLimit(2)
                .onTapGesture(count: 2) { draft = todo.title }
        }
    }

    /// Saves the edited title once: Return and losing focus can both ask for it.
    private func commit() {
        guard let text = draft else { return }
        draft = nil
        model.rename(todo.id, to: text)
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

/// The settings of one todo, edited in a session (5.5): 每天必做 switches at once, the rest is
/// committed once, when the popover goes away.
private struct TodoSettings: View {
    @ObservedObject var model: AppModel
    let id: UUID
    @State private var session: EditSession? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let shown = session, let todo = model.board.todo(id) {
                Toggle("每天必做", isOn: Binding(
                    get: { todo.isDaily },
                    set: { session = model.setDaily(id, $0) }
                ))
                TimeField(title: "提醒时间", time: left(\.remindAt, shown), showsDate: !todo.isDaily)
                TimeField(title: "最晚完成", time: left(\.dueAt, shown), showsDate: !todo.isDaily)
                Picker("紧急", selection: left(\.urgency, shown)) { Text("低").tag(1); Text("中").tag(2); Text("高").tag(3) }
                    .pickerStyle(.segmented)
                Picker("重要", selection: left(\.importance, shown)) { Text("低").tag(1); Text("中").tag(2); Text("高").tag(3) }
                    .pickerStyle(.segmented)
            }
        }
        .padding()
        .onAppear { session = model.beginEditing(id) }
        .onChange(of: session) { _, edited in
            if let edited { model.updateEditing(id, edited) }
        }
        // The popover goes away when it is closed, when its row goes away, and when the app loses focus.
        .onDisappear { model.endEditing(id) }
    }

    /// One of the values the user is leaving the popover with; `shown` stands in once the session is gone.
    private func left<Value>(_ field: WritableKeyPath<EditorValues, Value>, _ shown: EditSession) -> Binding<Value> {
        Binding(
            get: { (session ?? shown).left[keyPath: field] },
            set: { session?.left[keyPath: field] = $0 }
        )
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
