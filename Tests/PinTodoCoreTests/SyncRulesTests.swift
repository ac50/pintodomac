import XCTest
@testable import PinTodoCore

final class SyncRulesTests: XCTestCase {
    private let t = at("2026-12-12 12:03")
    private let on = SyncSettings(enabled: true, server: "https://todo.example.com", token: "0123456789abcdef")

    func testTimingValues() {
        XCTAssertEqual([SyncTiming.debounce, SyncTiming.connectTimeout, SyncTiming.readTimeout,
                        SyncTiming.liveness, SyncTiming.preCheckWait], [0.3, 10, 30, 60, 5])
        XCTAssertEqual(Board.batchLimit, 200)
    }

    func testSettingsTrimAndBuildTheURLs() {
        let settings = SyncSettings(enabled: true, server: " https://todo.example.com/ ", token: "  abc \n")
        XCTAssertEqual(settings.token, "abc")
        XCTAssertEqual(settings.syncURL?.absoluteString, "https://todo.example.com/v1/sync")
        XCTAssertEqual(settings.eventsURL?.absoluteString, "https://todo.example.com/v1/events")
    }

    func testPlainHttpIsNotAnAddress() {
        for server in ["http://todo.example.com", "https://"] {
            let settings = SyncSettings(enabled: true, server: server, token: "abc")
            XCTAssertFalse(settings.addressIsValid, server)
            XCTAssertNil(settings.syncURL, server)
        }
    }

    func testSSEParserJoinsChunks() {
        var parser = SSEParser()
        XCTAssertEqual(parser.feed(Data("event: seq\nda".utf8)), [])
        XCTAssertEqual(parser.feed(Data("ta: {\"epoch\":\"e1\",\"seq\":131}\n\n".utf8)),
                       [SSEEvent(name: "seq", data: "{\"epoch\":\"e1\",\"seq\":131}")])
    }

    func testSSEParserSkipsPingsAndReadsCRLF() {
        var parser = SSEParser()
        XCTAssertEqual(parser.feed(Data(": ping\n\n".utf8)), [])
        XCTAssertEqual(parser.feed(Data("event: seq\r\ndata: x\r\n\r\n".utf8)), [SSEEvent(name: "seq", data: "x")])
    }

    func testSSEParserKeepsAMultibyteCharacterSplitBetweenChunks() {
        var parser = SSEParser()
        let bytes = Array("data: 好\n\n".utf8)
        XCTAssertEqual(parser.feed(Data(bytes[0..<7])), [])
        XCTAssertEqual(parser.feed(Data(bytes[7...])), [SSEEvent(name: "message", data: "好")])
    }

    func testSyncNoticeReadsEpochAndSeq() {
        let notice = SyncNotice(data: "{\"epoch\":\"k3Jx9QmP2a\",\"seq\":131}")
        XCTAssertEqual(notice?.epoch, "k3Jx9QmP2a")
        XCTAssertEqual(notice?.seq, 131)
        XCTAssertNil(SyncNotice(data: "x"))
    }

    func testBackoffDoublesUpToAMinute() {
        var backoff = Backoff()
        XCTAssertEqual((0..<8).map { _ in backoff.next() }, [1, 2, 4, 8, 16, 32, 60, 60])
        backoff.reset()
        XCTAssertEqual(backoff.next(), 1)
    }

    func testGateEndsWhenTheServerAnswers() {
        var gate = PreCheckGate(start: t)
        XCTAssertEqual(gate.handle(.answered, at: t.addingTimeInterval(1)), .proceed)
        XCTAssertEqual(gate.handle(.timer, at: t.addingTimeInterval(5)), .ignore)
    }

    func testGateRetriesOnceWhenTheNetworkReturns() {
        var gate = PreCheckGate(start: t)
        XCTAssertEqual(gate.handle(.failedWithoutAnswer, at: t.addingTimeInterval(0.5)), .wait)
        XCTAssertEqual(gate.handle(.networkReturned, at: t.addingTimeInterval(2)), .retry)
        XCTAssertEqual(gate.handle(.networkReturned, at: t.addingTimeInterval(2.5)), .wait)
    }

    func testGateEndsAfterFiveSeconds() {
        var gate = PreCheckGate(start: t)
        XCTAssertEqual(gate.handle(.timer, at: t.addingTimeInterval(4.75)), .wait)
        XCTAssertEqual(gate.handle(.timer, at: t.addingTimeInterval(5)), .proceed)
    }

    func testOutcomesAllowSyncs() {
        for local in [false, true] {
            XCTAssertFalse(SyncOutcome.badToken.allows(fromLocalChange: local))
            for outcome in [SyncOutcome.none, .ok, .unreachable] {
                XCTAssertTrue(outcome.allows(fromLocalChange: local))
            }
        }
        XCTAssertFalse(SyncOutcome.refused(413).allows(fromLocalChange: false))
        XCTAssertTrue(SyncOutcome.refused(413).allows(fromLocalChange: true))
    }

    func testStatusLines() {
        func line(_ settings: SyncSettings, _ outcome: SyncOutcome, connected: Bool = true,
                  last: Date? = nil, rejected: Int = 0) -> String {
            return SyncStatusLine.text(settings: settings, outcome: outcome, connected: connected,
                                       lastSuccess: last, rejectedCount: rejected, calendar: cal)
        }
        XCTAssertEqual(line(SyncSettings(enabled: false, server: on.server, token: on.token), .none), "没有开启")
        XCTAssertEqual(line(SyncSettings(enabled: true, server: "http://x", token: "abc"), .none),
                       "地址要以 https:// 开头")
        XCTAssertEqual(line(on, .badToken), "口令不对")
        XCTAssertEqual(line(on, .refused(413)), "服务器拒绝了请求（413）")
        XCTAssertEqual(line(on, .unreachable), "连不上服务器")
        XCTAssertEqual(line(on, .ok, last: t), "已连接 · 12:03 同步过")
        XCTAssertEqual(line(on, .ok, connected: false, last: t), "未连接 · 12:03 同步过")
        XCTAssertEqual(line(on, .none), "已连接")
        XCTAssertEqual(line(on, .ok, last: t, rejected: 2), "已连接 · 12:03 同步过 · 有 2 条没同步上去")
    }
}
