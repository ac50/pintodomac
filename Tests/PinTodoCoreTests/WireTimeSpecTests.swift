import XCTest
import PinTodoCore

final class WireTimeSpecTests: XCTestCase {
    func testTimes() {
        runCases("times.json") { c in
            let parsed = WireTime.parse(try c.value("text") as? String ?? "")
            let valid = try c.value("valid") as? Bool
            XCTAssertEqual(parsed != nil, valid, c.label)
            guard let parsed, valid == true else { return }
            XCTAssertEqual(Int64(parsed.timeIntervalSince1970.rounded(.down)),
                           (try c.value("epochSeconds") as? NSNumber)?.int64Value, c.label)
            XCTAssertEqual(WireTime.format(parsed), try c.value("canonical") as? String, c.label)
        }
    }

    func testDays() {
        runCases("days.json") { c in
            XCTAssertEqual(WireTime.isDay(try c.value("text") as? String ?? ""), try c.value("valid") as? Bool, c.label)
        }
    }
}

final class WireTimeTests: XCTestCase {
    func testStartOfDayIsLocalMidnight() {
        XCTAssertEqual(WireTime.start(ofDay: "2026-12-12", calendar: cal), at("2026-12-12 00:00"))
        XCTAssertNil(WireTime.start(ofDay: "2026-02-30", calendar: cal))
    }

    func testDayPlusCrossesMonthsAndYears() {
        XCTAssertEqual(WireTime.day("2026-12-31", plus: 1, calendar: cal), "2027-01-01")
        XCTAssertEqual(WireTime.day("2026-03-01", plus: -1, calendar: cal), "2026-02-28")
    }

    func testMinuteAndSecondFloor() {
        XCTAssertEqual(WireTime.minute(at("2026-12-09 18:00:37")), at("2026-12-09 18:00"))
        XCTAssertEqual(WireTime.second(Date(timeIntervalSince1970: 1797079267.75)),
                       Date(timeIntervalSince1970: 1797079267))
    }
}
