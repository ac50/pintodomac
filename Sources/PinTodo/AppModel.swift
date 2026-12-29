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

/// A title being edited in place.
struct TitleEdit: Equatable {
    let id: UUID
    /// The title when the edit began. When the text is still this, nothing is saved:
    /// another device may have renamed the todo meanwhile.
    let original: String
    var text: String
}

/// The panel's two pages (done-page design 5.1).
enum PanelPage: String { case undone, done }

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
    /// Whether adding a todo opens its settings (menu: 添加后打开设置).
    @Published var openSettingsAfterAdd: Bool {
        didSet { UserDefaults.standard.set(openSettingsAfterAdd, forKey: "openSettingsAfterAdd") }
    }
    /// Minutes between two openings (menu: 定时展开); 0 is off.
    @Published var timedOpen: Int {
        didSet { UserDefaults.standard.set(timedOpen, forKey: "timedOpen") }
    }
    /// The page shown. Only show(_:) changes it.
    @Published private(set) var page: PanelPage
    /// What the menus of the 已完成 page say.
    @Published var historyQuery: HistoryQuery {
        didSet {
            UserDefaults.standard.set(historyQuery.range.rawValue, forKey: "historyRange")
            UserDefaults.standard.set(historyQuery.sort.rawValue, forKey: "historySort")
            UserDefaults.standard.set(historyQuery.reversed, forKey: "historyReversed")
        }
    }
    /// The todo whose settings the list should open now. Cleared once they are open, or will not open.
    @Published private(set) var settingsRequest: UUID?
    /// Bumped when a popover that was opened by settingsRequest ends; the add field takes focus.
    @Published private(set) var addFieldFocusTick = 0
    /// Bumped when the open settings were saved but the page stays: the list closes their popover.
    @Published private(set) var settingsCloseTick = 0
    /// The title being edited in place, if any. Kept here because a row can go away at any moment.
    /// Views hear of an edit beginning or ending, not of every letter.
    private(set) var titleEdit: TitleEdit? {
        willSet {
            if newValue?.id != titleEdit?.id { objectWillChange.send() }
        }
    }
    /// True while the panel is drawn as its edge strip. The panel sets it; views only read it.
    @Published var collapsed = false
    /// The sync server, its token and the switch (5.11). A new address or token starts over (5.9 重新开始):
    /// a local step, with no request of its own; the engine then syncs if sync is on.
    @Published var syncSettings: SyncSettings {
        didSet {
            UserDefaults.standard.set(syncSettings.enabled, forKey: "syncEnabled")
            UserDefaults.standard.set(syncSettings.server, forKey: "syncServer")
            UserDefaults.standard.set(syncSettings.token, forKey: "syncToken")
            if syncSettings.server != oldValue.server || syncSettings.token != oldValue.token {
                board.restart(epoch: nil)
                save()
            }
            engine.apply(syncSettings)
            refreshSyncStatus()
        }
    }
    /// The sync window's status line (5.11).
    @Published private(set) var syncStatus = ""

    /// Fires when a reminder or a deadline comes due.
    let alerts = PassthroughSubject<Void, Never>()
    /// Fires when the panel should open on its own.
    let timedOpens = PassthroughSubject<Void, Never>()
    /// Tells the panel to take the text being typed as it stands and give up the keyboard focus.
    /// The panel does it before send() returns.
    let typingEnds = PassthroughSubject<Void, Never>()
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
    /// The todo whose settings were opened by adding it, until that popover ends.
    private var autoOpened: UUID?
    /// How often something came due. show(_:) compares it to learn whether its own saving raised an alert.
    private var alertsRaised = 0
    /// The system uptime when an alert was last raised.
    private var lastAlert = -TimeInterval.infinity
    /// One for the model's whole life: it keeps the sorted completions from one redraw to the next.
    private let history = HistoryList()
    private var subscriptions: Set<AnyCancellable> = []
    private lazy var engine = SyncEngine(model: self)
    /// Fires once, at the next whole minute; minutePassed() then sets the next one.
    private var minuteTimer: Timer?
    /// Remembers the minute the panel last opened in on its own.
    private var timedOpening = TimedOpen()
    /// A check is waiting for its sync (5.7 step 1); checks asked for meanwhile are that check.
    private var checkWaiting = false

    private init() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        let storage = Storage(directory: URL.applicationSupportDirectory.appending(path: "PinTodo"))
        self.calendar = calendar
        self.storage = storage
        _pinned = Published(initialValue: UserDefaults.standard.object(forKey: "pinned") as? Bool ?? true)
        _edgeDocked = Published(initialValue: UserDefaults.standard.object(forKey: "edgeDocked") as? Bool ?? false)
        _openSettingsAfterAdd = Published(
            initialValue: UserDefaults.standard.object(forKey: "openSettingsAfterAdd") as? Bool ?? true)
        // A number the menu does not offer counts as off.
        let every = UserDefaults.standard.object(forKey: "timedOpen") as? Int ?? 0
        _timedOpen = Published(initialValue: TimedOpen.choices.contains(every) ? every : 0)
        _page = Published(initialValue: (UserDefaults.standard.object(forKey: "panelPage") as? String)
            .flatMap(PanelPage.init(rawValue:)) ?? .undone)
        // What was never saved, or is not known, falls back to the query's own default.
        var query = HistoryQuery()
        if let days = UserDefaults.standard.object(forKey: "historyRange") as? Int,
           let range = HistoryRange(rawValue: days) { query.range = range }
        if let name = UserDefaults.standard.object(forKey: "historySort") as? String,
           let sort = HistorySort(rawValue: name) { query.sort = sort }
        if let reversed = UserDefaults.standard.object(forKey: "historyReversed") as? Bool { query.reversed = reversed }
        _historyQuery = Published(initialValue: query)
        _syncSettings = Published(initialValue: SyncSettings(
            enabled: UserDefaults.standard.object(forKey: "syncEnabled") as? Bool ?? false,
            server: UserDefaults.standard.string(forKey: "syncServer") ?? "",
            token: UserDefaults.standard.string(forKey: "syncToken") ?? ""))
        let board = storage.loadBoard()
        _board = Published(initialValue: board)
        saved = board

        // Before the first check, so the check at launch syncs first too.
        engine.apply(syncSettings)
        refreshSyncStatus()
        check()
        setMinuteTimer()

        // The other times a check runs (5.7); the minute timer covers midnight. Not all of these say which
        // thread they are posted on, so they are handed to the main queue, where all the state lives.
        for name in [Notification.Name.NSSystemClockDidChange, Notification.Name.NSSystemTimeZoneDidChange] {
            NotificationCenter.default.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.minutePassed() }
                .store(in: &subscriptions)
        }
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.check() }
            .store(in: &subscriptions)
        // Waking (the Mac or only its screen) checks too. The engine hears of it first, in the same handler,
        // so the check finds the stream closed and syncs before it closes days (5.7).
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            NSWorkspace.shared.notificationCenter.publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.engine.woke()
                    self?.minutePassed()
                }
                .store(in: &subscriptions)
        }
        // Quitting saves the title being edited and ends every open popover's session (5.6).
        // Delivered at once: the app is about to exit.
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                self.endTyping()
                for id in Array(self.sessions.keys) { self.endEditing(id) }
            }
            .store(in: &subscriptions)
    }

    var undone: [Todo] { board.undone(at: now, calendar: calendar) }

    /// The lines of the 已完成 page: the first `limit` completions that match its menus and `filter`.
    func historyPage(filter: String, limit: Int) -> HistoryPage {
        history.page(of: board, historyQuery, filter: filter, limit: limit, at: now, calendar: calendar)
    }

    /// A check (5.7): syncs first when it should and waits for that at most SyncTiming.preCheckWait, then finishCheck.
    /// Runs at launch, every minute, on waking, when the clock or time zone changes, and when the app becomes active.
    func check() {
        guard !checkWaiting else { return }
        checkWaiting = true
        // Called exactly once, maybe at once, so the mark is always cleared.
        engine.syncBeforeCheck { [weak self] in
            self?.checkWaiting = false
            self?.finishCheck()
        }
    }

    // MARK: Pages

    /// Every change of page goes through here, a tab's and an alert's alike. Already there: nothing happens,
    /// so an alert does not interrupt typing on the 未完成 page.
    func show(_ page: PanelPage) {
        guard page != self.page else { return }
        let raised = alertsRaised
        // Saved while the old page is still there: a view that is going away may never say so.
        endTyping()
        // Before the sessions end, or the end of one would send the focus to an add field that is leaving.
        dropSettingsRequest()
        for id in Array(sessions.keys) { endEditing(id) }
        // An alert wants the 未完成 page, and this click must not cover it: the saving above raised it, however
        // long that took, or the same click did before it got here, as its press closes an open popover, which
        // saves too. The sessions have ended, so their popover must close as well: what is changed in it from
        // now on would not be saved.
        if page == .done
            && (alertsRaised != raised || ProcessInfo.processInfo.systemUptime - lastAlert < 0.5) {
            settingsCloseTick += 1
            return
        }
        self.page = page
        UserDefaults.standard.set(page.rawValue, forKey: "panelPage")
    }

    // MARK: Sync

    /// The next request: records waiting to go up and how they looked (5.9 step 1). Makes the deviceId on first use.
    func makeSyncBatch() -> (request: SyncRequest, sent: [SentRecord]) {
        let deviceId: String
        if let known = board.state.deviceId, !known.isEmpty {
            deviceId = known
        } else {
            deviceId = UUID().uuidString
            board.state.deviceId = deviceId
            save()
        }
        let batch = board.outgoing()
        let request = SyncRequest(deviceId: deviceId, since: board.state.lastSeq,
                                  todos: batch.todos, results: batch.results)
        return (request: request, sent: batch.sent)
    }

    /// Lays an answer over the board and saves it, records before state.json (5.9 step 2), and redraws.
    /// Not a local change: what comes next is the engine's to decide.
    func applySync(_ response: SyncResponse, sent: [SentRecord], since: Int64) -> ApplyOutcome {
        let outcome = board.apply(response, sent: sent, since: since)
        save()
        refreshSyncStatus()
        return outcome
    }

    /// Rebuilds syncStatus from the settings, how the engine stands and the rejected marks.
    func refreshSyncStatus() {
        let line = SyncStatusLine.text(settings: syncSettings, outcome: engine.outcome, connected: engine.connected,
                                       lastSuccess: engine.lastSuccess, rejectedCount: board.rejectedCount,
                                       calendar: calendar)
        if line != syncStatus { syncStatus = line }
    }

    // MARK: Local operations

    /// Adds a one-off todo with these levels; returns its id, or nil when nothing was added (blank title).
    /// When openSettingsAfterAdd is on, also sets settingsRequest to the new id.
    @discardableResult
    func add(_ title: String, urgency: Int = 2, importance: Int = 2) -> UUID? {
        let id = UUID()
        change { $0.add(id, title: title, urgency: urgency, importance: importance, at: $1, calendar: calendar) }
        guard board.todo(id) != nil else { return nil }
        if openSettingsAfterAdd {
            autoOpened = id
            settingsRequest = id
        }
        return id
    }

    /// 再加一条 (done-page design 5.8): the same title and levels again, on the 未完成 page.
    func addAgain(_ completion: Completion) {
        // The page first: changing it drops the settingsRequest that adding makes.
        show(.undone)
        add(completion.title, urgency: completion.urgency, importance: completion.importance)
    }

    func toggle(_ id: UUID) {
        // A click on the circle leaves the focus in the title field, and the row is about to go.
        if titleEdit?.id == id { endTyping() }
        // Ticking copies the levels and times into the day's result for good, and the popover may report its
        // end only after this click. Only with a session: endEditing alone would also move the focus when
        // the settings have not opened yet.
        if sessions[id] != nil { endEditing(id) }
        change { $0.toggle(id, at: $1, calendar: calendar) }
    }

    /// The circle on the 已完成 page. Whether it may still be unticked is decided at the moment of the click.
    func untick(_ completion: Completion) {
        change { $0.untick(completion, at: $1, calendar: calendar) }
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

    // MARK: Editing a title

    /// Before a field is taken away: ends the typing in the panel, then saves the title being edited.
    func endTyping() {
        typingEnds.send()
        commitTitleEdit()
    }

    /// Starts editing this todo's title; an edit of another title is ended first.
    func beginTitleEdit(_ todo: Todo) {
        guard titleEdit?.id != todo.id else { return }
        if titleEdit != nil { endTyping() }
        titleEdit = TitleEdit(id: todo.id, original: todo.title, text: todo.title)
    }

    /// The text so far. Ignored unless `id` is the one being edited: a field that is going away may still write.
    func setTitleEdit(_ id: UUID, _ text: String) {
        guard titleEdit?.id == id else { return }
        titleEdit?.text = text
    }

    /// Saves and ends the edit; with an id, only when the edit is that todo's.
    func commitTitleEdit(_ id: UUID? = nil) {
        guard let edit = titleEdit, id == nil || id == edit.id else { return }
        // First, so that asking again saves nothing: Return, losing focus and the field going away all ask.
        titleEdit = nil
        // A deleted todo keeps its title: its field goes away, and asks, only after the delete.
        if edit.text != edit.original && board.todo(edit.id)?.deletedAt == nil {
            rename(edit.id, to: edit.text)
        }
    }

    /// Esc: ends the edit without saving.
    func cancelTitleEdit() {
        titleEdit = nil
    }

    // MARK: Editing settings

    /// The settings asked for by adding a todo will not open: forgets the request, and that the add field
    /// wanted the focus back.
    func dropSettingsRequest() {
        settingsRequest = nil
        autoOpened = nil
    }

    /// Opens a session on the todo as it is now; nil when the todo is gone.
    /// The popover shows no title, so the title is never committed through it (renaming is a double click).
    func beginEditing(_ id: UUID) -> EditSession? {
        // An earlier popover may have gone away with its row without saying so: its changes are saved first.
        saveSession(id)
        // The popover is up, which is what was asked for.
        if settingsRequest == id { settingsRequest = nil }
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
        // Even when the session is already gone, the focus goes back to the add field.
        if id == autoOpened {
            autoOpened = nil
            addFieldFocusTick += 1
        }
        saveSession(id)
    }

    /// Takes the session out and saves what it holds. No session: nothing.
    private func saveSession(_ id: UUID) {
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

    /// Runs at every whole minute, and when the timer may have lost it: on waking, and when the clock or
    /// the time zone changes. Openings slept through are not made up for: only the present minute counts.
    private func minutePassed() {
        setMinuteTimer()
        check()
        // Does not wait for the check's sync: the panel opens on time.
        if timedOpening.isDue(every: timedOpen, at: Date(), calendar: calendar) { timedOpens.send() }
    }

    /// Sets the one minute timer for the next whole minute. A repeating one would stand still while the
    /// Mac sleeps and stay off the minute from then on. In the common modes, so it also fires while a menu is open.
    private func setMinuteTimer() {
        minuteTimer?.invalidate()
        // Always later than now, so the timer cannot set itself again and again within one minute.
        let next = WireTime.minute(Date()) + 60
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in self?.minutePassed() }
        RunLoop.main.add(timer, forMode: .common)
        minuteTimer = timer
    }

    /// 5.7 steps 2 to 4: closes finished days, raises reminders that came due since the last check, moves the clock.
    private func finishCheck() {
        let now = Date()
        let lastClosedDay = board.state.lastClosedDay
        let results = board.results
        board.closeDays(at: now, calendar: calendar)
        save()
        if board.results != results { engine.localChange() }
        if board.state.lastClosedDay != lastClosedDay {
            attempt { try storage.writeHistory(board.historyCSV(at: now, calendar: calendar)) }
        }
        raiseAlerts(upTo: now)
    }

    /// Raises due alerts on the data as it was (5.7), applies `body` with the current time, saves what changed.
    /// A local change never closes days and never waits; a changed todo or result is synced soon after.
    private func change(_ body: (inout Board, Date) -> Void) {
        let now = Date()
        raiseAlerts(upTo: now)
        let before = board
        body(&board, now)
        save()
        if board.todos != before.todos || board.results != before.results { engine.localChange() }
        // An edit clears a rejected mark, which the status line counts.
        refreshSyncStatus()
    }

    /// 5.7 steps 3 and 4: alerts for what came due after the last check, up to and including `now`,
    /// which becomes the last check. An alert shows the 未完成 page, where the todo is.
    private func raiseAlerts(upTo now: Date) {
        let due = !board.alerts(after: self.now, upTo: now, calendar: calendar).isEmpty
        // First: show(_:) may save, which comes through here again and would find the same todos due.
        self.now = now
        if due {
            alertsRaised += 1
            lastAlert = ProcessInfo.processInfo.systemUptime
            show(.undone)
            alerts.send()
        }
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
