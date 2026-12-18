import AppKit
import Combine
import Foundation
import PinTodoCore

/// An open 设置… popover (5.5): what it showed on opening, what it shows now, whether 每天必做 was switched.
struct EditSession: Equatable {
    var opened: EditorValues
    var left: EditorValues
    var dailyToggled: Bool
}

/// The app's state: all records, the time they were last checked, and how the panel is shown.
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var board: Board
    /// When the records were last checked. Rows read it, so their colours follow the clock.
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

    /// The board as the data files hold it, so a save writes only the files that changed.
    private var saved: Board
    /// The open 设置… popovers by todo. Not published: dragging a date would redraw the whole list.
    private var sessions: [UUID: EditSession] = [:]
    private var subscriptions: Set<AnyCancellable> = []

    private init() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let storage = Storage(directory: URL.applicationSupportDirectory.appending(path: "PinTodo"))
        self.calendar = calendar
        self.storage = storage
        _pinned = Published(initialValue: UserDefaults.standard.object(forKey: "pinned") as? Bool ?? true)
        _edgeDocked = Published(initialValue: UserDefaults.standard.object(forKey: "edgeDocked") as? Bool ?? false)
        let board = storage.loadBoard()
        _board = Published(initialValue: board)
        saved = board

        check()
        let nextMinute = calendar.nextDate(after: Date(), matching: DateComponents(second: 0),
                                           matchingPolicy: .nextTime) ?? Date()
        let timer = Timer(fire: nextMinute, interval: 60, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(timer, forMode: .common)

        // The other times a check runs (5.7); the minute timer covers midnight. Not all of these say which
        // thread they are posted on, so they are handed to the main queue, where all the state lives.
        let triggers: [(NotificationCenter, Notification.Name)] = [
            (NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
            (NSWorkspace.shared.notificationCenter, NSWorkspace.screensDidWakeNotification),
            (NotificationCenter.default, Notification.Name.NSSystemClockDidChange),
            (NotificationCenter.default, Notification.Name.NSSystemTimeZoneDidChange),
            (NotificationCenter.default, NSApplication.didBecomeActiveNotification),
        ]
        for (center, name) in triggers {
            center.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.check() }
                .store(in: &subscriptions)
        }
        // Quitting ends every open popover's session (5.6). Delivered at once: the app is about to exit.
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                for id in Array(self.sessions.keys) { self.endEditing(id) }
            }
            .store(in: &subscriptions)
    }

    var undone: [Todo] { board.undone(at: now, calendar: calendar) }
    var done: [Todo] { board.done(at: now, calendar: calendar) }

    /// Closes finished days, raises reminders that came due since the last check, and moves the clock (5.7).
    /// Runs at launch, every minute, on waking, when the clock or time zone changes, and when the app becomes active.
    func check() {
        let now = Date()
        let lastClosedDay = board.state.lastClosedDay
        board.closeDays(at: now, calendar: calendar)
        save()
        if board.state.lastClosedDay != lastClosedDay {
            attempt { try storage.writeHistory(board.historyCSV(at: now, calendar: calendar)) }
        }
        raiseAlerts(upTo: now)
    }

    // MARK: Local operations

    func add(_ title: String) {
        change { $0.add(UUID(), title: title, at: $1, calendar: calendar) }
    }

    func toggle(_ id: UUID) {
        change { $0.toggle(id, at: $1, calendar: calendar) }
    }

    func rename(_ id: UUID, to title: String) {
        change { $0.rename(id, to: title, at: $1, calendar: calendar) }
    }

    func delete(_ id: UUID) {
        change { $0.delete(id, at: $1, calendar: calendar) }
    }

    /// `destination` is SwiftUI onMove's index into `undone`.
    func moveUndone(_ id: UUID, to destination: Int) {
        change { $0.moveUndone(id, to: destination, at: $1, calendar: calendar) }
    }

    // MARK: Editing

    /// Opens a session on the todo as it is now; nil when the todo is gone.
    /// The popover shows no title, so the title is never committed through it (renaming is a double click).
    func beginEditing(_ id: UUID) -> EditSession? {
        guard let todo = board.todo(id) else { return nil }
        let values = EditorValues(todo)
        let session = EditSession(opened: values, left: values, dailyToggled: false)
        sessions[id] = session
        return session
    }

    /// Keeps what the popover shows now. A session that has already ended stays ended.
    func updateEditing(_ id: UUID, _ session: EditSession) {
        guard sessions[id] != nil else { return }
        sessions[id] = session
    }

    /// Switches 每天必做 at once (its own operation). Returns the session with dailyToggled set, and with
    /// remindAt and dueAt following the switch where the user has not touched them (left == opened).
    /// A touched time stays touched; on daily → one-off it moves onto today at the user's clock time.
    func setDaily(_ id: UUID, _ on: Bool) -> EditSession? {
        let record = board.todo(id)
        change { $0.setDaily(id, on, at: $1, calendar: calendar) }
        guard var session = sessions[id], let before = record, let after = board.todo(id) else { return nil }
        // `now` is the time change() just gave Board.setDaily.
        let shown = EditorValues.followingDailySwitch(opened: session.opened, left: session.left,
                                                      before: before, after: after, at: now, calendar: calendar)
        session.opened = shown.opened
        session.left = shown.left
        session.dailyToggled = true
        sessions[id] = session
        return session
    }

    /// Board.finishEditing with the session's values, then forgets the session. No session: nothing.
    func endEditing(_ id: UUID) {
        guard let session = sessions.removeValue(forKey: id) else { return }
        change {
            $0.finishEditing(id, opened: session.opened, left: session.left, dailyToggled: session.dailyToggled,
                             at: $1, calendar: calendar)
        }
    }

    /// Writes history.csv, then opens the data folder (5.12).
    func openDataFolder() {
        attempt { try storage.writeHistory(board.historyCSV(at: Date(), calendar: calendar)) }
        NSWorkspace.shared.open(storage.directory)
    }

    // MARK: Private

    /// Raises due alerts on the data as it was (5.7), applies `body` with the current time, saves what changed.
    /// A local change never closes days and never waits.
    private func change(_ body: (inout Board, Date) -> Void) {
        let now = Date()
        raiseAlerts(upTo: now)
        body(&board, now)
        save()
    }

    /// 5.7 steps 3 and 4: alerts for what came due after the last check, up to and including `now`;
    /// then `now` becomes the last check.
    private func raiseAlerts(upTo now: Date) {
        if !board.alerts(after: self.now, upTo: now, calendar: calendar).isEmpty {
            alerts.send()
        }
        self.now = now
    }

    /// Writes the files that differ from the saved board. After a failed write the old board is kept,
    /// so the next save tries those files again.
    private func save() {
        guard board != saved else { return }
        attempt {
            try storage.save(board, over: saved)
            saved = board
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { NSLog("PinTodo: %@", String(describing: error)) }
    }
}
