import XCTest
@testable import PinTodoCore

final class TimeChoicesTests: XCTestCase {
    func testHoursAreZeroToTwentyThree() {
        XCTAssertEqual(TimeChoices.hours, Array(0...23))
    }

    func testMinutesOnFiveMinuteSteps() {
        let steps = stride(from: 0, through: 55, by: 5).map { $0 }
        XCTAssertEqual(TimeChoices.minutes(including: nil), steps)
        XCTAssertEqual(TimeChoices.minutes(including: 30), steps)
    }

    func testMinutesIncludeAnOffStepValue() {
        XCTAssertEqual(TimeChoices.minutes(including: 7), [0, 5, 7, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55])
        XCTAssertEqual(Array(TimeChoices.minutes(including: 59).suffix(2)), [55, 59])
    }

    func testDefaultTimeRoundsUpToTheNextMark() {
        XCTAssertEqual(TimeChoices.defaultTime(after: at("2026-12-19 10:43:20"), calendar: cal), at("2026-12-19 11:45"))
    }

    func testDefaultTimeOnAMarkStays() {
        XCTAssertEqual(TimeChoices.defaultTime(after: at("2026-12-19 10:45"), calendar: cal), at("2026-12-19 11:45"))
    }

    func testDefaultTimeCrossesMidnight() {
        XCTAssertEqual(TimeChoices.defaultTime(after: at("2026-12-19 23:58"), calendar: cal), at("2026-12-20 01:00"))
    }

    func testSettingHourKeepsMinuteAndDay() {
        XCTAssertEqual(TimeChoices.setting(hour: 9, of: at("2026-12-19 18:07:37"), calendar: cal), at("2026-12-19 09:07"))
    }

    func testSettingMinuteKeepsHourAndDay() {
        XCTAssertEqual(TimeChoices.setting(minute: 30, of: at("2026-12-19 18:07"), calendar: cal), at("2026-12-19 18:30"))
    }

    func testSettingDayKeepsTheClock() {
        XCTAssertEqual(TimeChoices.setting(day: at("2026-12-25 03:00"), of: at("2026-12-19 18:07"), calendar: cal), at("2026-12-25 18:07"))
    }

    // The day calendar. The Mac's graphical date picker turns its page by moving its date to the same day of the
    // next or previous month; that must not pick the day.

    func testTurningToTheNextMonthThenPickingADay() {
        let value = at("2026-12-19 18:07")
        var page = TimeChoices.CalendarPage(showing: value)
        XCTAssertNil(page.select(at("2027-01-19 18:07"), calendar: cal))
        XCTAssertEqual(page.shown, at("2027-01-19 18:07"))
        let day = page.select(at("2027-01-05 18:07"), calendar: cal)
        XCTAssertEqual(day, at("2027-01-05 18:07"))
        XCTAssertEqual(TimeChoices.setting(day: day!, of: value, calendar: cal), at("2027-01-05 18:07"))
    }

    func testTurningBackAMonth() {
        var page = TimeChoices.CalendarPage(showing: at("2026-12-19 18:07"))
        XCTAssertNil(page.select(at("2026-11-19 18:07"), calendar: cal))
        XCTAssertEqual(page.shown, at("2026-11-19 18:07"))
    }

    func testTurningToAShorterMonthLandsOnItsLastDay() {
        var page = TimeChoices.CalendarPage(showing: at("2027-01-31 09:00"))
        XCTAssertNil(page.select(at("2027-02-28 09:00"), calendar: cal))
        XCTAssertNil(page.select(at("2027-03-28 09:00"), calendar: cal))
        XCTAssertEqual(page.shown, at("2027-03-28 09:00"))
    }

    func testADayOfTheShownMonthIsPicked() {
        var page = TimeChoices.CalendarPage(showing: at("2026-12-19 18:07"))
        XCTAssertEqual(page.select(at("2026-12-05 18:07"), calendar: cal), at("2026-12-05 18:07"))
        var again = TimeChoices.CalendarPage(showing: at("2026-12-19 18:07"))
        XCTAssertEqual(again.select(at("2026-12-19 18:07"), calendar: cal), at("2026-12-19 18:07"))
    }

    func testAnotherDayOfAnotherMonthIsPicked() {
        // An arrow key past the end of the month, or a picker that turns its page without moving its date.
        var page = TimeChoices.CalendarPage(showing: at("2026-12-31 18:07"))
        XCTAssertEqual(page.select(at("2027-01-01 18:07"), calendar: cal), at("2027-01-01 18:07"))
        var other = TimeChoices.CalendarPage(showing: at("2026-12-19 18:07"))
        XCTAssertEqual(other.select(at("2027-01-05 18:07"), calendar: cal), at("2027-01-05 18:07"))
    }
}
