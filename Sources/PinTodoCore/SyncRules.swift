import Foundation

/// The sync timings of design 5.7 and 5.9, in seconds.
public enum SyncTiming {
    /// Local changes are gathered for 300 ms before they are sent.
    public static let debounce: TimeInterval = 0.3
    public static let connectTimeout: TimeInterval = 10
    public static let readTimeout: TimeInterval = 30
    /// No byte for 60 s means the event stream is gone.
    public static let liveness: TimeInterval = 60
    /// The longest wait for the sync before a check.
    public static let preCheckWait: TimeInterval = 5
}

/// The address and token of the sync server (5.11).
public struct SyncSettings: Equatable {
    public var enabled: Bool
    public var server: String {
        didSet { server = server.trimmingCharacters(in: .whitespacesAndNewlines) }
    }
    public var token: String {
        didSet { token = token.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    public init(enabled: Bool, server: String, token: String) {
        self.enabled = enabled
        self.server = server.trimmingCharacters(in: .whitespacesAndNewlines)
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Starts with "https://" and names a host.
    public var addressIsValid: Bool {
        guard server.hasPrefix("https://"), let host = URL(string: server)?.host else { return false }
        return !host.isEmpty
    }

    public var syncURL: URL? { endpoint("/v1/sync") }
    public var eventsURL: URL? { endpoint("/v1/events") }

    private func endpoint(_ path: String) -> URL? {
        guard addressIsValid else { return nil }
        var base = server
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + path)
    }
}

public struct SSEEvent: Equatable {
    public var name: String
    public var data: String

    public init(name: String, data: String) {
        self.name = name
        self.data = data
    }
}

/// Turns the bytes of a text/event-stream into events.
public struct SSEParser {
    private var buffer = Data()
    private var name: String?
    private var dataLines: [String] = []

    public init() {}

    /// Bytes in, finished events out. A partial line waits for the next chunk; "\r\n" ends a line too;
    /// comment lines (": ping") give nothing; data lines of one event are joined with "\n".
    public mutating func feed(_ data: Data) -> [SSEEvent] {
        buffer.append(data)
        var events: [SSEEvent] = []
        // Lines are cut on bytes, so a UTF-8 character split between chunks is never decoded half way.
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineBytes = buffer[buffer.startIndex..<newline]
            buffer = Data(buffer[buffer.index(after: newline)...])
            var line = String(decoding: lineBytes, as: UTF8.self)
            if line.hasSuffix("\r") { line.removeLast() }
            if let event = take(line) { events.append(event) }
        }
        return events
    }

    private mutating func take(_ line: String) -> SSEEvent? {
        if line.isEmpty {
            defer { name = nil; dataLines = [] }
            guard !dataLines.isEmpty else { return nil }
            return SSEEvent(name: name ?? "message", data: dataLines.joined(separator: "\n"))
        }
        if line.hasPrefix(":") { return nil }
        let field: String
        var value = ""
        if let colon = line.firstIndex(of: ":") {
            field = String(line[line.startIndex..<colon])
            value = String(line[line.index(after: colon)...])
            if value.hasPrefix(" ") { value.removeFirst() }
        } else {
            field = line
        }
        if field == "event" {
            name = value
        } else if field == "data" {
            dataLines.append(value)
        }
        return nil
    }
}

/// The "seq" event of the stream: the server's epoch and its newest sequence number.
public struct SyncNotice: Equatable {
    public var epoch: String
    public var seq: Int64

    /// The data of an "event: seq" line pair, {"epoch":"…","seq":131}; nil for anything else.
    public init?(data: String) {
        guard let object = try? Wire.object(Data(data.utf8)) as? [String: Any],
              let epoch = object["epoch"] as? String,
              let value = object["seq"], let seq = Wire.integer(value) else { return nil }
        self.epoch = epoch
        self.seq = seq
    }
}

/// The growing pause between reconnects and retries.
public struct Backoff {
    private var step = 0

    public init() {}

    /// 1, 2, 4, 8, 16, 32, then 60 seconds for ever (5.9).
    public mutating func next() -> TimeInterval {
        let seconds = step < 6 ? TimeInterval(1 << step) : 60
        if step < 6 { step += 1 }
        return seconds
    }

    public mutating func reset() {
        step = 0
    }
}

/// 5.7 step 1: when the wait before a check ends.
public struct PreCheckGate {
    public enum Event { case answered, failedWithoutAnswer, networkReturned, timer }
    public enum Action { case wait, retry, proceed, ignore }

    private let deadline: Date
    private var finished = false
    private var failed = false

    public init(start: Date) {
        deadline = start.addingTimeInterval(SyncTiming.preCheckWait)
    }

    /// .proceed exactly once: on any answer from the server, or for any event at or after start + 5 s.
    /// .retry when the network returns after a failure without an answer (once per failure).
    /// .ignore for every event after .proceed.
    public mutating func handle(_ event: Event, at now: Date) -> Action {
        if finished { return .ignore }
        if event == .answered || now >= deadline {
            finished = true
            return .proceed
        }
        switch event {
        case .failedWithoutAnswer:
            failed = true
        case .networkReturned:
            if failed {
                failed = false
                return .retry
            }
        case .answered, .timer:
            break
        }
        return .wait
    }
}

/// How the last sync attempt ended.
public enum SyncOutcome: Equatable {
    case none, ok, unreachable, badToken, refused(Int)

    /// Whether a sync may start after this outcome (5.9): a bad token stops everything until the settings
    /// change; a refusal stops automatic retries but a local change tries again.
    public func allows(fromLocalChange: Bool) -> Bool {
        switch self {
        case .badToken: return false
        case .refused: return fromLocalChange
        case .none, .ok, .unreachable: return true
        }
    }
}

public enum SyncStatusLine {
    /// 5.11. First match: 没有开启 (off); 地址要以 https:// 开头; 口令不对; 服务器拒绝了请求（<code>）;
    /// 连不上服务器; then 已连接 or 未连接, followed by " · HH:mm 同步过" once a sync has succeeded.
    /// With rejected records, " · 有 N 条没同步上去" is added to whichever line it is.
    public static func text(settings: SyncSettings, outcome: SyncOutcome, connected: Bool,
                            lastSuccess: Date?, rejectedCount: Int, calendar: Calendar) -> String {
        var line: String
        if !settings.enabled {
            line = "没有开启"
        } else if !settings.addressIsValid {
            line = "地址要以 https:// 开头"
        } else if outcome == .badToken {
            line = "口令不对"
        } else if case .refused(let code) = outcome {
            line = "服务器拒绝了请求（\(code)）"
        } else if outcome == .unreachable {
            line = "连不上服务器"
        } else {
            line = connected ? "已连接" : "未连接"
            if let last = lastSuccess {
                line += " · \(Stamp.string(last, "HH:mm", calendar)) 同步过"
            }
        }
        if rejectedCount > 0 { line += " · 有 \(rejectedCount) 条没同步上去" }
        return line
    }
}
