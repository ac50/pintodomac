import Combine
import Foundation
import PinTodoCore

/// The app's state: the list, the time it was last checked, and how the panel is shown.
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var list: TodoList
    /// When the list was last checked. Rows read it, so their colours follow the clock.
    @Published private(set) var now = Date()
    @Published var panelVisible = true
    @Published var pinned: Bool {
        didSet { UserDefaults.standard.set(pinned, forKey: "pinned") }
    }
    /// Whether the panel docks to a screen edge and collapses to a strip there.
    @Published var edgeDocked: Bool {
        didSet { UserDefaults.standard.set(edgeDocked, forKey: "edgeDocked") }
    }
    /// True while the panel is drawn as its edge strip. The panel sets it; views only read it.
    @Published var collapsed = false

    /// Fires when a reminder or a deadline comes due.
    let alerts = PassthroughSubject<Void, Never>()
    let calendar: Calendar
    let storage: Storage
    /// Keeps the minute timer punctual while the panel is hidden or covered; App Nap
    /// would otherwise slow it down and reminders would come late. The Mac can still sleep.
    private let activity = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "到点提醒")

    private init() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let storage = Storage(directory: URL.applicationSupportDirectory.appending(path: "PinTodo"))
        self.calendar = calendar
        self.storage = storage
        _pinned = Published(initialValue: UserDefaults.standard.object(forKey: "pinned") as? Bool ?? true)
        _edgeDocked = Published(initialValue: UserDefaults.standard.object(forKey: "edgeDocked") as? Bool ?? false)
        _list = Published(initialValue: storage.load() ?? TodoList(day: Stamp.day(Date(), calendar)))

        check()
        let nextMinute = calendar.nextDate(after: Date(), matching: DateComponents(second: 0),
                                           matchingPolicy: .nextTime) ?? Date()
        let timer = Timer(fire: nextMinute, interval: 60, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Closes finished days, raises reminders that came due since the last check, and
    /// moves the clock. Runs at launch, every minute, and before every change.
    func check() {
        let now = Date()
        let day = list.day
        let lines = list.settle(at: now, calendar: calendar)
        if list.day != day {
            attempt {
                try storage.appendHistory(lines)
                try storage.save(list)
            }
        }
        if list.hasAlert(after: self.now, upTo: now, calendar: calendar) {
            alerts.send()
        }
        self.now = now
    }

    /// Applies a change and saves it. Checking first keeps a change made just after
    /// midnight, or just after waking, out of the day that has already ended.
    func change(_ body: (inout TodoList) -> Void) {
        check()
        body(&list)
        attempt { try storage.save(list) }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { NSLog("PinTodo: %@", String(describing: error)) }
    }
}
