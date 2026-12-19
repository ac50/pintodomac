import AppKit
import Combine
import Foundation
import Network
import PinTodoCore

/// Keeps this Mac in step with the server: one POST /v1/sync at a time and, while sync is on, an event
/// stream that stays open. Both sessions deliver on the main queue, so all of its state lives on the main thread.
final class SyncEngine: NSObject, URLSessionDataDelegate {
    /// The event stream has answered 200 and is open.
    private(set) var connected = false {
        didSet { if connected != oldValue { model?.refreshSyncStatus() } }
    }
    /// How the last request ended.
    private(set) var outcome: SyncOutcome = .none {
        didSet { if outcome != oldValue { model?.refreshSyncStatus() } }
    }
    private(set) var lastSuccess: Date? {
        didSet { model?.refreshSyncStatus() }
    }

    /// The event stream's request timeout, longer than SyncTiming.liveness: only the watchdog decides it is gone.
    private static let streamTimeout: TimeInterval = 120
    private static let watchdogInterval: TimeInterval = 5
    /// A second wake notice within this many seconds of the first belongs to the same wake.
    private static let wakeMerge: TimeInterval = 1

    private weak var model: AppModel?
    private var settings = SyncSettings(enabled: false, server: "", token: "")
    private var subscriptions: Set<AnyCancellable> = []

    // Each timer below stops when it is replaced or set to nil.

    // POST /v1/sync
    private let syncSession = URLSession(configuration: .ephemeral, delegate: nil, delegateQueue: .main)
    /// The request in flight: the one in-flight mark.
    private var inFlight: URLSessionDataTask?
    /// A sync was asked for while a request was out: exactly one more follows it.
    private var queued = false
    private var syncBackoff = Backoff()
    private var connectTimer: Timer? { willSet { connectTimer?.invalidate() } }
    private var retryTimer: Timer? { willSet { retryTimer?.invalidate() } }
    private var debounceTimer: Timer? { willSet { debounceTimer?.invalidate() } }

    // GET /v1/events
    private lazy var eventSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = SyncEngine.streamTimeout
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()
    private var streamTask: URLSessionDataTask?
    private var parser = SSEParser()
    /// When the stream last gave a byte, in system uptime, which a change of the clock does not move.
    private var lastByte: TimeInterval = 0
    private var streamBackoff = Backoff()
    private var watchdog: Timer? { willSet { watchdog?.invalidate() } }
    private var reconnectTimer: Timer? { willSet { reconnectTimer?.invalidate() } }

    // Sleep
    /// When woke() last reconnected, in system uptime. Cleared on going to sleep, since uptime stands still
    /// during sleep and a wake after it must always reconnect.
    private var lastWake: TimeInterval?

    // The network
    private var monitor: NWPathMonitor?
    /// Whether the last path seen was usable; nil until the monitor first reports.
    private var online: Bool?

    // The wait before a check (5.7 step 1)
    private var gate: PreCheckGate?
    private var waiting: [() -> Void] = []
    private var gateTimer: Timer? { willSet { gateTimer?.invalidate() } }

    init(model: AppModel) {
        self.model = model
        super.init()
        // Handed to the main queue, where all the state lives. Waking has no subscription here: AppModel
        // calls woke() before its own check, so the order of the two does not rest on NotificationCenter.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.willSleep() }
            .store(in: &subscriptions)
    }

    private var isActive: Bool { settings.enabled && settings.addressIsValid }

    // MARK: Settings

    /// Starts, stops, or reconnects after the address or token changed.
    func apply(_ settings: SyncSettings) {
        let old = self.settings
        let wasActive = isActive
        self.settings = settings
        guard isActive else {
            stop()
            return
        }
        // Still on, with the same address and token: nothing to start again.
        if wasActive && old == settings { return }
        stop()
        // Changed settings try again whatever the last answer was (5.9).
        outcome = .none
        syncBackoff.reset()
        streamBackoff.reset()
        start()
    }

    /// Watches the network, opens the event stream and syncs.
    private func start() {
        // A cancelled monitor cannot start again, so every start makes a new one.
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in self?.pathChanged(path.status == .satisfied) }
        monitor.start(queue: .main)
        self.monitor = monitor
        openStream()
        sync()
    }

    /// Stops everything that would start a request. A request in flight still finishes and is applied (5.9).
    private func stop() {
        releaseGate()
        closeStream()
        reconnectTimer = nil
        debounceTimer = nil
        retryTimer = nil
        queued = false
        monitor?.cancel()
        monitor = nil
        online = nil
    }

    // MARK: POST /v1/sync

    /// Syncs SyncTiming.debounce after the last call.
    func localChange() {
        guard isActive, outcome != .badToken else { return }
        debounceTimer = schedule(after: SyncTiming.debounce) { [weak self] in
            self?.debounceTimer = nil
            self?.sync(fromLocalChange: true)
        }
    }

    /// One request in flight; a call meanwhile queues exactly one more.
    /// Sends one POST /v1/sync (or queues one). While outcome is .refused only a call from
    /// localChange() (fromLocalChange: true) sends; while .badToken nothing sends.
    func sync(fromLocalChange: Bool = false) {
        guard isActive, outcome.allows(fromLocalChange: fromLocalChange) else { return }
        guard inFlight == nil else {
            queued = true
            return
        }
        send()
    }

    private func send() {
        guard isActive, let model, let url = settings.syncURL else { return }
        let batch = model.makeSyncBatch()
        let body: Data
        do {
            body = try Wire.data(batch.request.wire())
        } catch {
            NSLog("PinTodo: %@", String(describing: error))
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(settings.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = SyncTiming.readTimeout
        let sent = batch.sent
        let since = batch.request.since
        let sentWith = settings
        let task = syncSession.dataTask(with: request) { [weak self] data, response, error in
            self?.finish(data, response, error, sent: sent, since: since, sentWith: sentWith)
        }
        inFlight = task
        retryTimer = nil
        // URLSession has no connect timeout of its own: nothing sent by then means no connection.
        connectTimer = schedule(after: SyncTiming.connectTimeout) { [weak self] in
            guard let task = self?.inFlight, task.countOfBytesSent == 0 else { return }
            task.cancel()
        }
        task.resume()
    }

    /// The answer to the request in flight, or its failure (5.9 step 2 to 4).
    private func finish(_ data: Data?, _ response: URLResponse?, _ error: Error?,
                        sent: [SentRecord], since: Int64, sentWith: SyncSettings) {
        inFlight = nil
        connectTimer = nil
        // Sent before the address or token changed: the board has started over for the new ones, and this
        // answer (a 401 for an old token too) says nothing about them. Ask with the new ones instead.
        guard sentWith.server == settings.server && sentWith.token == settings.token else {
            queued = false
            sync()
            return
        }
        let status = error == nil ? (response as? HTTPURLResponse)?.statusCode : nil
        var again = false
        if status == 200, let data, let answer = try? SyncResponse(wire: Wire.object(data)), let model {
            again = model.applySync(answer, sent: sent, since: since).syncAgain || queued
            syncBackoff.reset()
            outcome = .ok
            lastSuccess = Date()
        } else {
            let reason = status.map { "HTTP \($0)" } ?? error?.localizedDescription ?? "no answer"
            NSLog("PinTodo: %@", "sync: \(reason)")
            if status == 401 {
                refuseToken()
            } else if let status, (400..<500).contains(status) {
                // Not retried by itself; a local change, new settings or a launch try again.
                outcome = .refused(status)
            } else {
                // 5xx, an unreadable 200, no answer, a timeout: nothing changes; try again after a pause.
                outcome = .unreachable
                retryLater()
            }
        }
        queued = false
        feedGate(status == nil ? .failedWithoutAnswer : .answered)
        if again { sync() }
    }

    private func retryLater() {
        guard isActive else { return }
        retryTimer = schedule(after: syncBackoff.next()) { [weak self] in
            self?.retryTimer = nil
            self?.sync()
        }
    }

    /// A 401 from either endpoint: nothing syncs by itself until the address or token changes.
    private func refuseToken() {
        outcome = .badToken
        closeStream()
        reconnectTimer = nil
        retryTimer = nil
        debounceTimer = nil
        queued = false
    }

    // MARK: GET /v1/events

    private func openStream() {
        guard isActive, outcome != .badToken, streamTask == nil, let url = settings.eventsURL else { return }
        reconnectTimer = nil
        var request = URLRequest(url: url)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        // A proxy that compresses the stream would buffer pings and events.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("Bearer \(settings.token)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = SyncEngine.streamTimeout
        let task = eventSession.dataTask(with: request)
        streamTask = task
        parser = SSEParser()
        lastByte = ProcessInfo.processInfo.systemUptime
        watchdog = schedule(after: SyncEngine.watchdogInterval, repeats: true) { [weak self] in
            self?.checkLiveness()
        }
        task.resume()
    }

    /// Closes the stream and its watchdog. The caller decides whether to reconnect.
    private func closeStream() {
        streamTask?.cancel()
        streamTask = nil
        watchdog = nil
        connected = false
    }

    /// The stream ended, failed, was turned away or went quiet: reconnect after the next pause.
    private func streamLost() {
        closeStream()
        guard isActive, outcome != .badToken else { return }
        reconnectTimer = schedule(after: streamBackoff.next()) { [weak self] in
            self?.reconnectTimer = nil
            self?.openStream()
        }
    }

    /// No byte for SyncTiming.liveness, not even a ping, means the stream is gone (5.9).
    private func checkLiveness() {
        guard streamTask != nil, ProcessInfo.processInfo.systemUptime - lastByte >= SyncTiming.liveness else { return }
        streamLost()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard dataTask === streamTask else {
            completionHandler(.cancel)
            return
        }
        lastByte = ProcessInfo.processInfo.systemUptime
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 200 {
            completionHandler(.allow)
            connected = true
            streamBackoff.reset()
            sync()
            return
        }
        completionHandler(.cancel)
        if status == 401 {
            refuseToken()
        } else {
            streamLost()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard dataTask === streamTask else { return }
        lastByte = ProcessInfo.processInfo.systemUptime
        for event in parser.feed(data) where event.name == "seq" {
            guard let notice = SyncNotice(data: event.data), let state = model?.board.state else { continue }
            if notice.epoch != state.epoch || notice.seq != state.lastSeq { sync() }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // A stream closed here has been replaced or let go already.
        guard task === streamTask else { return }
        streamLost()
    }

    // MARK: Sleep and the network

    /// The Mac is going to sleep: a check still waiting goes on now, before sleep, so the check on waking
    /// starts its own wait and syncs first (5.7).
    private func willSleep() {
        lastWake = nil
        releaseGate()
        closeStream()
    }

    /// The Mac or its screen woke: the stream counts as gone; reconnect at once, with no pause (5.9).
    /// AppModel calls this on didWake and screensDidWake, before its check, so the check finds the stream
    /// closed and syncs first (5.7).
    func woke() {
        let now = ProcessInfo.processInfo.systemUptime
        // A system wake sends both notices: the second, this soon after, finds a stream that is new already.
        if let lastWake, now - lastWake < SyncEngine.wakeMerge { return }
        lastWake = now
        syncBackoff.reset()
        streamBackoff.reset()
        closeStream()
        openStream()
    }

    private func pathChanged(_ satisfied: Bool) {
        let wasOnline = online
        online = satisfied
        guard isActive, satisfied, wasOnline == false else { return }
        // The network came back (5.9).
        syncBackoff.reset()
        streamBackoff.reset()
        if !connected {
            closeStream()
            openStream()
        }
        sync()
        feedGate(.networkReturned)
    }

    // MARK: The wait before a check

    /// 5.7 step 1: calls `proceed` at once, without a request, when sync is off, the address is invalid,
    /// outcome is .badToken or .refused, or the event stream is connected; otherwise syncs and
    /// calls it when the PreCheckGate opens.
    /// `proceed` is always called exactly once, even when the wait is cancelled.
    func syncBeforeCheck(_ proceed: @escaping () -> Void) {
        // The check's own sync is no local change: allows(fromLocalChange: false) is false for .badToken and .refused.
        guard isActive, outcome.allows(fromLocalChange: false), !connected else {
            proceed()
            return
        }
        waiting.append(proceed)
        // A check asked for while one waits goes on with it.
        guard gate == nil else { return }
        gate = PreCheckGate(start: Date())
        // When the timer fires the wait has run its full length, whatever the wall clock did meanwhile.
        gateTimer = schedule(after: SyncTiming.preCheckWait) { [weak self] in
            self?.feedGate(.timer, at: .distantFuture)
        }
        sync()
    }

    private func feedGate(_ event: PreCheckGate.Event, at now: Date = Date()) {
        guard var current = gate else { return }
        let action = current.handle(event, at: now)
        gate = current
        switch action {
        case .proceed:
            releaseGate()
        case .retry:
            // A request already out since the network came back is that retry.
            if inFlight == nil { sync() }
        case .wait, .ignore:
            break
        }
    }

    /// Lets every waiting check go on, exactly once, then drops the gate and stops its timer. The wait is
    /// cleared before the closures run, so a check they start waits on its own, with its own timer.
    private func releaseGate() {
        let proceeds = waiting
        let timer = gateTimer
        waiting = []
        gate = nil
        for proceed in proceeds { proceed() }
        if gateTimer === timer { gateTimer = nil }
    }

    /// A timer on the main run loop in the common modes, so it also fires while a menu is open.
    private func schedule(after seconds: TimeInterval, repeats: Bool = false, _ body: @escaping () -> Void) -> Timer {
        let timer = Timer(timeInterval: seconds, repeats: repeats) { _ in body() }
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }
}
