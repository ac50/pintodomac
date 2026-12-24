import PinTodoCore
import SwiftUI

/// The settings of one todo, edited in a session (5.5): 每天必做 switches at once, the rest is
/// committed once, when the popover goes away.
struct TodoSettings: View {
    @ObservedObject var model: AppModel
    let id: UUID
    @State private var session: EditSession? = nil

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            if let shown = session, let todo = model.board.todo(id) {
                GridRow {
                    Text("每天必做")
                    Toggle("每天必做", isOn: Binding(
                        get: { todo.isDaily },
                        set: { session = model.setDaily(id, $0) }
                    ))
                    .labelsHidden()
                }
                TimeField(title: "提醒时间", time: left(\.remindAt, shown), showsDate: !todo.isDaily,
                          calendar: model.calendar)
                TimeField(title: "最晚完成", time: left(\.dueAt, shown), showsDate: !todo.isDaily,
                          calendar: model.calendar)
                GridRow {
                    Text("紧急")
                    Picker("紧急", selection: left(\.urgency, shown)) { Text("低").tag(1); Text("中").tag(2); Text("高").tag(3) }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                }
                GridRow {
                    Text("重要")
                    Picker("重要", selection: left(\.importance, shown)) { Text("低").tag(1); Text("中").tag(2); Text("高").tag(3) }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                }
            }
        }
        .frame(width: 300)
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

/// Rows of the settings grid: a switch for a time, and while it is on a day (when `showsDate`)
/// and an hour and minute to pick.
private struct TimeField: View {
    let title: String
    @Binding var time: Date?
    let showsDate: Bool
    let calendar: Calendar
    @State private var showsCalendar = false

    var body: some View {
        GridRow {
            Text(title)
            Toggle(title, isOn: Binding(
                get: { time != nil },
                set: { time = $0 ? TimeChoices.defaultTime(after: Date(), calendar: calendar) : nil }
            ))
            .labelsHidden()
        }
        if let value = time {
            if showsDate {
                GridRow {
                    Text("日期").padding(.leading, 12)
                    Button(Stamp.string(value, "M月d日", calendar)) { showsCalendar = true }
                        .popover(isPresented: $showsCalendar) {
                            DayCalendar(value: value, calendar: calendar) { day in
                                time = TimeChoices.setting(day: day, of: value, calendar: calendar)
                                showsCalendar = false
                            }
                        }
                }
            }
            GridRow {
                Text("时间").padding(.leading, 12)
                HStack(spacing: 4) {
                    Picker("", selection: Binding(
                        get: { calendar.component(.hour, from: value) },
                        set: { time = TimeChoices.setting(hour: $0, of: value, calendar: calendar) }
                    )) {
                        ForEach(TimeChoices.hours, id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    Text(":")
                    Picker("", selection: Binding(
                        get: { calendar.component(.minute, from: value) },
                        set: { time = TimeChoices.setting(minute: $0, of: value, calendar: calendar) }
                    )) {
                        ForEach(TimeChoices.minutes(including: calendar.component(.minute, from: value)),
                                id: \.self) { Text(String(format: "%02d", $0)).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
            }
        }
    }
}

/// The calendar for the day of a time. Turning its page to another month changes nothing outside it;
/// a click on a day is passed to `pick` (`TimeChoices.CalendarPage`).
private struct DayCalendar: View {
    let value: Date
    let calendar: Calendar
    let pick: (Date) -> Void
    /// The page the user turned to; nil while the calendar shows `value`.
    @State private var turned: TimeChoices.CalendarPage? = nil

    var body: some View {
        DatePicker("", selection: Binding(
            get: { (turned ?? TimeChoices.CalendarPage(showing: value)).shown },
            set: { date in
                var page = turned ?? TimeChoices.CalendarPage(showing: value)
                if let day = page.select(date, calendar: calendar) {
                    pick(day)
                } else {
                    turned = page
                }
            }
        ), displayedComponents: .date)
        .datePickerStyle(.graphical)
        .labelsHidden()
        .padding()
        // Each opening starts on the page of `value`.
        .onAppear { turned = nil }
    }
}

extension Binding {
    /// Whether the settings of `key` are the open ones, for a page that holds which row's are. When they change
    /// from one row to another, the first popover says late that it closed, and that must not close the second.
    func holds<Key: Equatable>(_ key: Key) -> Binding<Bool> where Value == Key? {
        Binding<Bool>(
            get: { wrappedValue == key },
            set: { shown in
                if shown {
                    wrappedValue = key
                } else if wrappedValue == key {
                    wrappedValue = nil
                }
            }
        )
    }
}
